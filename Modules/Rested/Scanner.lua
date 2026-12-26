local ADDON, root = ...
local ns = root.RS   -- modulens namnrymd (Modules\Module.lua); koden nedan kommer från RestedAlts
-- Scanner: läser den inloggade karaktärens XP, rested, om den står i en inn/stad och Well Rested-ranken, och
-- skriver en ögonblicksbild i db.chars (Store.lua). Alla spel-API går via pcall tills de är verifierade (PLAN.md §7).
--   XP:      UnitLevel, UnitXP, UnitXPMax, GetXPExhaustion (nil = ingen rested), IsResting, GetMaxPlayerLevel
--   Legacy:  C_Traits.GetNodeInfo(C_Traits.GetConfigIDByTreeID(1188), 110301).activeRank, som NaowhForever läser
--            Frequent Flier (NaowhForever_QoL\Travel\Flight.lua)
-- Var karaktären står när den loggar ut avgör takten tills den loggar in igen. Vid PLAYER_LOGOUT svarar XP-API:t
-- dock med nollor (sett i spelet 2026-12-03: xp 0, xpMax 0, fel nivå), så ingen läsning görs då: bilden är den
-- senaste från en händelse eller 30 s-tickern. En läsning med xpMax 0 räknas alltid som misslyckad.
local Store = ns.Store
local Scanner = {}
ns.Scanner = Scanner

Scanner.WELL_RESTED_NODE = 110301      -- TraitNode, spell 1225478 (DB2 1.60.1.71139)
Scanner.WELL_RESTED_SPELL = 1225478
Scanner.ADVENTURE_TREE = 1188          -- Constants.LegacyConsts.LEGACY_TREE_ADVENTURE_ID
Scanner.FALLBACK_MAX_LEVEL = 60

local function num(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, v = pcall(fn, ...)
  -- "secret values" i 12.x går inte att räkna med: prova
  if ok and type(v) == "number" and pcall(function() return v + 0 end) then return v end
  return nil
end

function Scanner.AdventureTree()
  local LC = Constants and Constants.LegacyConsts
  return (LC and LC.LEGACY_TREE_ADVENTURE_ID) or Scanner.ADVENTURE_TREE
end

-- Well Rested-ranken 0-5, eller nil om Legacy-trädet inte går att läsa (inte upplåst, API saknas).
-- Andra värdet: nodens maxRanks (för proben).
function Scanner.WellRestedRank()
  if not (C_Traits and C_Traits.GetConfigIDByTreeID and C_Traits.GetNodeInfo) then return nil end
  local ok, config = pcall(C_Traits.GetConfigIDByTreeID, Scanner.AdventureTree())
  if not ok or not config then return nil end
  local ok2, node = pcall(C_Traits.GetNodeInfo, config, Scanner.WELL_RESTED_NODE)
  if not ok2 or type(node) ~= "table" then return nil end
  local rank = tonumber(node.activeRank)
  if not rank then return nil end
  return math.max(0, math.min(Store.WR_MAX, rank)), tonumber(node.maxRanks)
end

function Scanner.MaxLevel()
  return num(GetMaxPlayerLevel) or Scanner.FALLBACK_MAX_LEVEL
end

-- Läser läget just nu. nil om XP inte gick att läsa.
function Scanner.Read()
  local level, xp, xpMax = num(UnitLevel, "player"), num(UnitXP, "player"), num(UnitXPMax, "player")
  if not level or not xp or not xpMax or xpMax <= 0 or level <= 0 then return nil end
  local resting = false
  if IsResting then
    local ok, v = pcall(IsResting)
    resting = ok and v == true
  end
  return {
    level = level, xp = xp, xpMax = xpMax,
    rested = num(GetXPExhaustion) or 0,
    resting = resting,
    maxed = level >= Scanner.MaxLevel() or nil,
    wr = (Scanner.WellRestedRank()),
  }
end

-- Realm: GetRealmName, annars GetNormalizedRealmName. På Forever live är båda tomma, och då blir nyckeln bara
-- namnet. UnitFullName används inte: på Forever är dess andra värde efternamnet, inte realm.
function Scanner.Realm()
  for _, fn in ipairs({ GetRealmName, GetNormalizedRealmName }) do
    local ok, r = pcall(fn)
    if ok and type(r) == "string" and r ~= "" then return r end
  end
  return ""
end

-- Hela namnet "Förnamn Efternamn". UnitNameUnmodified ger (förnamn, efternamn) på Forever; UnitName som reserv.
function Scanner.PlayerName()
  local fn = UnitNameUnmodified or UnitName
  if not fn then return "Unknown" end
  local ok, first, surname = pcall(fn, "player")
  if not ok then return "Unknown" end
  local sep = Constants and Constants.CharacterNameSeparatorConsts
    and Constants.CharacterNameSeparatorConsts.CHARACTERNAME_SURNAME_SEPARATOR or " "
  local ok2, full = pcall(Store.FullName, first, surname, sep)   -- secret values kan inte slås ihop
  return (ok2 and full) or (type(first) == "string" and first) or "Unknown"
end

function Scanner.PlayerKey()
  local name = Scanner.PlayerName()
  local realm = Scanner.Realm()
  return Store.CharKey(name, realm), name, realm
end

local WATCHED = { "level", "xp", "xpMax", "rested", "resting", "wr", "capSeen", "maxed" }
local URGENT = { "level", "resting", "wr", "maxed" }   -- ändrar takten eller taket: skickas direkt

-- Skriver en ny ögonblicksbild. reason: "login", "event", "tick", "manual".
-- Returnerar true om något annat än tiden ändrades.
function Scanner.Scan(reason)
  local db = ns.db
  if not db then return false end
  Store.maxLevel = Scanner.MaxLevel()
  local now = ns.Now()
  local r = Scanner.Read()
  db.lastScan = { at = now, reason = reason, ok = r ~= nil }
  if not r then return false end
  local key, name, realm = Scanner.PlayerKey()
  local rec = db.chars[key]
  if not rec then
    rec = { name = name, realm = realm }
    db.chars[key] = rec
  end
  local old = {}
  for _, k in ipairs(WATCHED) do old[k] = rec[k] end
  rec.class = (UnitClass and select(2, UnitClass("player"))) or rec.class
  rec.faction = (UnitFactionGroup and UnitFactionGroup("player")) or rec.faction
  rec.account, rec.accountLabel = db.account.id, db.account.label
  rec.level, rec.xp, rec.xpMax, rec.rested, rec.resting, rec.maxed = r.level, r.xp, r.xpMax, r.rested, r.resting, r.maxed
  if r.wr ~= nil then rec.wr = r.wr end   -- oläsbart träd: behåll det senast lästa
  -- skyddsnät: mer rested än det antagna taket betyder att taket är högre än antaget (PLAN.md §2)
  if r.xpMax > 0 and not r.maxed then
    local share = r.rested / r.xpMax
    if share > Store.REST_CAP * Store.Bonus(rec.wr) + 0.005 and share > (rec.capSeen or 0) then rec.capSeen = share end
  end
  rec.updatedAt = now
  local changed, urgent = false, false
  for _, k in ipairs(WATCHED) do if old[k] ~= rec[k] then changed = true end end
  for _, k in ipairs(URGENT) do if old[k] ~= rec[k] then urgent = true end end
  -- Bylund Forever: t är postens tid i synken och rör sig bara när innehållet ändras (annars blir kontona aldrig lika)
  if changed or not rec.t then rec.t = now end
  if changed then
    ns:Fire("DataChanged")
    if ns.Comm then ns.Comm.OnLocalChange(urgent) end
  end
  ns:Fire("Scanned", reason)
  return changed
end

-- XP-händelser kommer tätt när man levlar: samla ihop till en läsning per sekund.
function Scanner.OnEvent(event)
  ns.Debounce("Scan", 1, function() Scanner.Scan("event") end)
end
