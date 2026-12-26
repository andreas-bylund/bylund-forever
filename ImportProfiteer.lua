local ADDON, ns = ...
-- Import från Forever Profiteer: dess sparade historik (ForeverProfiteerDB.ledger) läses in i Bylund Forever.
-- Bara datan läses, och bara när Forever Profiteer är påslaget (då finns ForeverProfiteerDB). Inget i den ändras.
--   ledger.tx       = { { char = "Namn Efternamn-?", type, amount, t, itemID, name, qty, other }, ... }  -> ledger
--   ledger.goldLog  = { [char] = { { t, koppar }, ... } }                                                 -> goldlog
--   ledger.chars    = { [char] = { class, level, faction } }                                              -> char
-- En karaktär hämtas en gång (db.imported.profiteer[karaktär] = gränsen). Gränsen är tiden för Bylund Forevers
-- första egna ledgerpost för karaktären (eller nu): det som hänt efter den har Bylund Forever redan spelat in
-- själv, och tas inte med, så inget räknas två gånger.
local Store, Snap, Log = ns.Store, ns.Snap, ns.Log
local FP = {}
ns.ImportProfiteer = FP

-- Profiteers typ -> { vår kod, tecken }. Typer som saknas här (expired, cancelled ...) hoppas över.
FP.TYPES = {
  sale = { "AS", 1 }, buy = { "AB", -1 }, deposit = { "AD", -1 },
  vsale = { "VS", 1 }, vbuy = { "VB", -1 }, repair = { "RP", -1 },
  mailin = { "MI", 1 }, mailout = { "MO", -1 },
  quest = { "QR", 1 }, loot = { "LT", 1 },
  tradein = { "TI", 1 }, tradeout = { "TO", -1 },
  flight = { "FL", -1 }, train = { "TR", -1 },
  otherin = { "OI", 1 }, otherout = { "OO", -1 },
}
local OWN = { MI = "XI", MO = "XO", TI = "XI", TO = "XO" }

function FP.Source()
  local ok, src = pcall(rawget, _G, "ForeverProfiteerDB")
  if ok and type(src) == "table" and type(src.ledger) == "table" then return src.ledger end
  return nil
end

-- "Bylund Shamani-?" -> "Bylund Shamani"
function FP.Key(name)
  if type(name) ~= "string" then return nil end
  name = name:gsub("%-[^%- ]*$", "")
  return Store.NormalizeName(name)
end

local function str(v) return type(v) == "string" and v ~= "" and v or nil end

-- Returnerar nil om Forever Profiteer inte har någon data här, annars
-- { tx = intagna poster, gold = intagna guldpunkter, chars = karaktärer som hämtades, skipped = poster som hoppades
--   över (okänd typ eller utan belopp), already = karaktärer som redan var hämtade }.
function FP.Run(db, now)
  local src = FP.Source()
  if not src then return nil end
  db.imported = db.imported or {}
  db.imported.profiteer = db.imported.profiteer or {}
  local done = db.imported.profiteer
  local res = { tx = 0, gold = 0, chars = 0, skipped = 0, already = 0 }
  local oldest = now - (Store.datasets.ledger.keep or 400 * 86400)
  local lines = {}

  -- alla egna karaktärer med små bokstäver: Profiteer sparar motparten som den skrevs ("Bank bylund")
  local function ownNames()
    local set = {}
    for key in pairs(Snap.All(db, "char")) do set[key:lower()] = key end
    return set
  end

  -- vilka karaktärer finns i källan, och vilka är nya för oss
  local keys, cut = {}, {}
  local function consider(name)
    local key = FP.Key(name)
    if not key or keys[key] ~= nil then return key end
    if done[key] or Store.Forgotten(db, key, now) then
      keys[key] = false
      if done[key] then res.already = res.already + 1 end
    else
      keys[key] = true
      local first = Log.List(db, "ledger", key)[1]
      cut[key] = first and first.t or now
      for _, e in ipairs(Log.List(db, "ledger", key)) do if e.t < cut[key] then cut[key] = e.t end end
    end
    return key
  end
  for _, e in ipairs(type(src.tx) == "table" and src.tx or {}) do if type(e) == "table" then consider(e.char) end end
  for name in pairs(type(src.goldLog) == "table" and src.goldLog or {}) do consider(name) end

  -- karaktärerna själva, om de inte redan är kända
  for name, c in pairs(type(src.chars) == "table" and src.chars or {}) do
    local key = FP.Key(name)
    if key and keys[key] and type(c) == "table" and not Snap.Get(db, "char", key) then
      Snap.Merge(db, "char", key, { name = key, class = str(c.class), faction = str(c.faction), level = tonumber(c.level),
        account = db.account.id, accountLabel = db.account.label, t = 1 })
    end
  end
  local own = ownNames()

  -- transaktionerna, äldst först så löpnumren följer tiden
  local list = {}
  for _, e in ipairs(type(src.tx) == "table" and src.tx or {}) do
    if type(e) == "table" and tonumber(e.t) then list[#list + 1] = e end
  end
  table.sort(list, function(a, b) return a.t < b.t end)
  for _, e in ipairs(list) do
    local key = FP.Key(e.char)
    if key and keys[key] and e.t < cut[key] and e.t >= oldest then
      local map, amount = FP.TYPES[e.type or ""], tonumber(e.amount)
      if map and amount and amount > 0 then
        local code = map[1]
        local who = str(e.other)
        local mine = who and own[(Store.NormalizeName(who) or who):lower()]
        if mine and OWN[code] then code, who = OWN[code], mine end
        local item = tonumber(e.itemID)
        local entry = Log.Append(db, "ledger", key, { type = code, copper = map[2] * math.floor(amount), item = item,
          name = (not item) and (code ~= "QR") and str(e.name) or nil, qty = (item or str(e.name)) and tonumber(e.qty) or nil,
          who = who, t = math.floor(e.t) }, now)
        lines[#lines + 1] = Log.Line("ledger", key, entry)
        res.tx = res.tx + 1
      else
        res.skipped = res.skipped + 1
      end
    end
  end

  -- guldhistoriken: punkter före vår egen första
  for name, points in pairs(type(src.goldLog) == "table" and src.goldLog or {}) do
    local key = FP.Key(name)
    if key and keys[key] and type(points) == "table" then
      local first = now
      for _, e in ipairs(Log.List(db, "goldlog", key)) do if e.t < first then first = e.t end end
      local sorted = {}
      for _, p in ipairs(points) do
        local t, copper = type(p) == "table" and tonumber(p[1]), type(p) == "table" and tonumber(p[2])
        if t and copper and copper >= 0 and t < first and t >= oldest then sorted[#sorted + 1] = { t, copper } end
      end
      table.sort(sorted, function(a, b) return a[1] < b[1] end)
      local last
      for _, p in ipairs(sorted) do
        if not last or p[1] - last >= ns.Gold.STEP then   -- samma gleshet som våra egna punkter
          local entry = Log.Append(db, "goldlog", key, { copper = math.floor(p[2]), t = math.floor(p[1]) }, now)
          lines[#lines + 1] = Log.Line("goldlog", key, entry)
          res.gold = res.gold + 1
          last = p[1]
        end
      end
      local newest = sorted[#sorted]
      if newest and not Snap.Get(db, "gold", key) then
        local rec = Snap.Put(db, "gold", key, { copper = math.floor(newest[2]) }, math.floor(newest[1]))
        if rec then lines[#lines + 1] = Snap.Line("gold", key, rec) end
      end
    end
  end

  for key, new in pairs(keys) do
    if new then done[key] = cut[key]; res.chars = res.chars + 1 end
  end
  if ns.Comm and db == ns.db then
    for _, line in ipairs(lines) do ns.Comm.Push(line) end
  end
  return res
end
