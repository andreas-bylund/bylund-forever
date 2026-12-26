local ADDON, ns = ...
-- Import: hämtar från de gamla addonernas sparade data. Bara läsning; inget i dem ändras.
-- Identity: konto-id, kontonamn, betrodda och dolda karaktärer från CraftCooldowns eller RestedAlts (en gång).
-- Data: deras karaktärsposter (cooldowns, rested) och inställningar. Posterna hämtas vid varje laddning så länge
-- den gamla addonen är påslagen (nyast vinner); inställningarna bara första gången.
-- Deras data finns bara om addonerna är påslagna (de står som OptionalDeps, så de laddas före den här).
-- Forever Profiteers ledger hämtas i M6 (PLAN.md §5).
local Store = ns.Store
local Import = {}
ns.Import = Import

Import.SOURCES = { "CraftCooldownsDB", "RestedAltsDB" }

local function source(name)
  local ok, src = pcall(rawget, _G, name)
  if ok and type(src) == "table" and type(src.account) == "table" and type(src.account.id) == "string" then return src end
  return nil
end

-- Konto-id tas bara över till en ny databas (force = nil); namn, betrodda och dolda läggs till det som finns.
-- Returnerar källans namn och antal nya betrodda, eller nil om inget fanns att hämta.
function Import.Identity(db, force)
  db.imported = db.imported or {}
  if db.imported.identity and not force then return nil end
  for _, name in ipairs(Import.SOURCES) do
    local src = source(name)
    if src then
      if not db.account.id then db.account.id = src.account.id end
      if (not db.account.label or db.account.label == "") and type(src.account.label) == "string" and src.account.label ~= "" then
        db.account.label = src.account.label
      end
      for id, a in pairs(type(src.accounts) == "table" and src.accounts or {}) do
        if type(id) == "string" and type(a) == "table" then
          db.accounts[id] = db.accounts[id] or {}
          if not db.accounts[id].label and type(a.label) == "string" and a.label ~= "" then db.accounts[id].label = a.label end
        end
      end
      local n = 0
      for key, how in pairs(type(src.trusted) == "table" and src.trusted or {}) do
        local k = Store.NormalizeName(key)
        if k and not k:find("-", 1, true) and db.trusted[k] == nil then
          db.trusted[k] = (how == "manual") and "manual" or "auto"
          n = n + 1
        end
      end
      for key, v in pairs(type(src.hidden) == "table" and src.hidden or {}) do
        local k = Store.NormalizeName(key)
        if k and v then db.hidden[k] = true end
      end
      db.imported.identity = name
      return name, n
    end
  end
  return nil
end

-- ---------------------------------------------------------------- cooldowns och rested
local function copy(v)
  if type(v) ~= "table" then return v end
  local t = {}
  for k, x in pairs(v) do t[k] = copy(x) end
  return t
end

-- Källa -> dataset, plats i db och vilka inställningar som följer med.
Import.DATA = {
  { source = "CraftCooldownsDB", dataset = "cd", slot = "cd",
    settings = { "showShort", "readyOnly", "alerts", "popup", "ahCut", "popupScope", "sound" } },
  { source = "RestedAltsDB", dataset = "rested", slot = "rested",
    settings = { "hideMaxed", "alerts", "popup", "warnHours", "sound" } },
}

-- CraftCooldowns och RestedAlts skapade varsitt konto-id för samma WoW-konto (sett i spelet 2026-12-10: fyra
-- "konton" i stället för två). Aliases räknar ut vilka id som är samma konto och sparar db.alias[gammalt] = riktigt.
-- Det riktiga är det som källan med vårt eget konto-id använder (den identiteten togs ifrån, normalt
-- CraftCooldowns); så väljer alla konton samma. Ett id i en annan källa hör ihop med det riktiga om
--   1. det är den källans eget id (då är det vårt konto), eller
--   2. samma karaktär står under ett annat id i huvudkällan, eller
--   3. kontonamnet är detsamma som exakt ett kontos i huvudkällan.
-- Returnerar antal nya alias.
function Import.Aliases(db)
  db.alias = db.alias or {}
  local own = db.account.id
  local primary
  for _, name in ipairs(Import.SOURCES) do
    local src = source(name)
    if src and src.account.id == own then primary = src; break end
  end
  if not primary then return 0 end
  local pchars = type(primary.chars) == "table" and primary.chars or {}
  -- kontonamn -> id i huvudkällan (false = flera id har samma namn)
  local byLabel = {}
  local function label(id, text)
    if type(id) ~= "string" or id == "" or type(text) ~= "string" or text == "" then return end
    if byLabel[text] == nil or byLabel[text] == id then byLabel[text] = id else byLabel[text] = false end
  end
  label(own, primary.account.label)
  for id, a in pairs(type(primary.accounts) == "table" and primary.accounts or {}) do
    if type(a) == "table" and (id == own or a.lastSeen) then label(id, a.label) end
  end
  for _, rec in pairs(pchars) do
    if type(rec) == "table" then label(rec.account, rec.accountLabel) end
  end
  local n = 0
  local function alias(old, real)
    if type(old) ~= "string" or old == "" or not real or old == real or old == own or db.alias[old] or db.alias[real] then return end
    db.alias[old] = real
    n = n + 1
  end
  for _, name in ipairs(Import.SOURCES) do
    local src = source(name)
    if src and src ~= primary then
      alias(src.account.id, own)
      local labels = {}
      for id, a in pairs(type(src.accounts) == "table" and src.accounts or {}) do
        if type(a) == "table" then labels[id] = a.label end
      end
      for key, rec in pairs(type(src.chars) == "table" and src.chars or {}) do
        if type(rec) == "table" and rec.account ~= src.account.id then
          local same = pchars[key]
          if type(same) == "table" and same.account then alias(rec.account, same.account)
          else alias(rec.account, byLabel[rec.accountLabel or labels[rec.account] or ""] or nil) end
        end
      end
    end
  end
  return n
end

-- Skriver om alla sparade poster och kontolistan efter db.alias. Returnerar antal ändrade poster.
function Import.ApplyAliases(db)
  local n = 0
  if not next(db.alias or {}) then return 0 end
  for _, set in pairs(db.snap or {}) do
    for _, rec in pairs(set) do
      local real = type(rec) == "table" and db.alias[rec.account or ""]
      if real then rec.account = real; n = n + 1 end
    end
  end
  for old, real in pairs(db.alias) do
    local a = db.accounts[old]
    if a then
      local b = db.accounts[real] or {}
      db.accounts[real] = b
      b.label = b.label or a.label
      b.lastSeen = math.max(tonumber(b.lastSeen) or 0, tonumber(a.lastSeen) or 0)
      db.accounts[old] = nil
    end
  end
  return n
end

-- Returnerar { [källa] = antal intagna poster } (bara källor som fanns).
-- Efter "Delete all data" hämtas inget av sig självt (då vore knappen meningslös); force = knappen i Settings.
function Import.Data(db, force)
  local Snap = ns.Snap
  local result = {}
  db.imported = db.imported or {}
  if db.imported.identity == "reset" and not force then return result end
  Import.Aliases(db)
  for _, d in ipairs(Import.DATA) do
    local src = source(d.source)
    if src then
      local n = 0
      for _, rec in pairs(type(src.chars) == "table" and src.chars or {}) do
        local t = type(rec) == "table" and tonumber(rec.updatedAt)
        -- bara poster i Forever-form: hela namnet, ingen realm
        if t and type(rec.name) == "string" and rec.name ~= "" and (rec.realm or "") == "" then
          local new = copy(rec)
          new.t = t
          local key = Store.CharKey(new.name)
          if Snap.Merge(db, d.dataset, key, new) then n = n + 1 end
          -- karaktären själv, om den inte redan är känd (cooldown-posten har ingen nivå, så den får inte skriva över)
          if not Snap.Get(db, "char", key) then
            Snap.Merge(db, "char", key, { name = new.name, class = new.class, faction = new.faction, account = new.account,
              accountLabel = new.accountLabel, level = new.level, t = t })
          end
        end
      end
      if force or not db.imported[d.slot] then
        local s = type(src.settings) == "table" and src.settings or {}
        for _, k in ipairs(d.settings) do
          if s[k] ~= nil then db[d.slot].settings[k] = s[k] end
        end
        if type(src.ui) == "table" and src.ui.groupByAccount ~= nil then db[d.slot].ui.groupByAccount = src.ui.groupByAccount end
        db.imported[d.slot] = d.source
      end
      result[d.source] = n
    end
  end
  Import.ApplyAliases(db)
  return result
end
