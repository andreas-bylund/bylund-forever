local ADDON, root = ...
local ns = root.CD   -- modulens namnrymd (Modules\Module.lua); koden nedan kommer från CraftCooldowns
-- Scanner: läser den inloggade karaktärens cooldowns och skriver dem i db.chars.
-- Tre källor (alla pcall-skyddade tills §7 i PLAN.md är verifierad):
--   1. spell-API: IsPlayerSpell / C_SpellBook.IsSpellKnown + C_Spell.GetSpellCooldown (fungerar utan yrkesfönster?)
--   2. recept-API: C_TradeSkillUI.GetRecipeInfo(.learned) + GetRecipeCooldown, bara när yrkesfönstret är öppet
--   3. föremål: C_Item.GetItemCount + C_Container.GetItemCooldown (Salt Shaker)
-- Ett "0 kvar" från spell-API:t får bara skriva över en framtida tid om API:t har visat sig fungera
-- (db.probe.spellApiWorks), annars kunde ett API som alltid svarar 0 nollställa riktiga cooldowns.
-- Vid UNIT_SPELLCAST_SUCCEEDED sätts en uppskattning direkt (datans längd), som nästa riktiga läsning ersätter.
local Store = ns.Store
local Scanner = {}
ns.Scanner = Scanner

-- spellID -> grupp
local bySpell = {}
for _, def in ipairs(ns.COOLDOWNS) do
  for _, s in ipairs(def.spells) do bySpell[s[1]] = { def = def, seconds = s[3] } end
end
Scanner.bySpell = bySpell

local function call(fn, ...) return ns.Call(fn, ...) end

function Scanner.IsKnown(spellID)
  if IsPlayerSpell then
    local ok, v = call(IsPlayerSpell, spellID)
    if ok and v then return true, "IsPlayerSpell" end
  end
  if C_SpellBook and C_SpellBook.IsSpellKnown then
    local ok, v = call(C_SpellBook.IsSpellKnown, spellID)
    if ok and v then return true, "IsSpellKnown" end
  end
  return false
end

-- Dedicated Study ger essences först när båda primära och alla tre sekundära yrken är 300. Forever (Camelot):
-- GetProfessions() = prof1, prof2, First Aid, Fishing, Cooking; GetProfessionInfo(i) ger nivån som tredje värde.
-- Returnerar true/false, plus det lägsta yrket { name, rank } (saknat yrke = rank 0). nil om API:t inte svarar.
local TRADESKILL_SLOTS = 5
function Scanner.Tradeskills()
  if not GetProfessions or not GetProfessionInfo then return nil end
  local res = { pcall(GetProfessions) }
  if not res[1] then return nil end
  local maxed, lowest = true, nil
  for i = 1, TRADESKILL_SLOTS do
    local idx, name, rank = res[i + 1], nil, 0
    if idx then
      local ok, n, _, r = pcall(GetProfessionInfo, idx)
      if not ok then return nil end
      name, rank = n, tonumber(r) or 0
    end
    if rank < 300 then maxed = false end
    if not lowest or rank < lowest.rank then lowest = { name = name, rank = rank } end
  end
  return maxed, lowest
end

-- Yrkena karaktären har nu: { [skillLine] = true }, eller nil om spelet inte svarar säkert. GetProfessionInfo ger
-- skillLine som sjunde värde (171 = Alchemy, samma id som def.profession). Ett yrke utan id = svaret går inte att lita på.
function Scanner.Professions()
  if not GetProfessions or not GetProfessionInfo then return nil end
  local res = { pcall(GetProfessions) }
  if not res[1] then return nil end
  local have = {}
  for i = 1, TRADESKILL_SLOTS do
    local idx = res[i + 1]
    if idx then
      local info = { pcall(GetProfessionInfo, idx) }
      local line = info[1] and info[8]
      if type(line) ~= "number" or (issecretvalue and issecretvalue(line)) then return nil end
      have[line] = true
    end
  end
  return have
end

-- Legacy-träden (Constants.LegacyConsts.LEGACY_TREE_*_ID; 1188 = Adventure som reserv) som går att läsa nu:
-- { { tree, config }, ... }. Tom lista = Legacy-datan är inte laddad (eller inte upplåst).
function Scanner.LegacyTrees()
  local out, seen = {}, {}
  local T = C_Traits
  if not (T and T.GetConfigIDByTreeID) then return out end
  local ids = { 1188 }
  for k, v in pairs((Constants and Constants.LegacyConsts) or {}) do
    if type(k) == "string" and k:match("^LEGACY_TREE_.+_ID$") and type(v) == "number" then ids[#ids + 1] = v end
  end
  table.sort(ids)
  for _, tree in ipairs(ids) do
    if not seen[tree] then
      seen[tree] = true
      local ok, config = pcall(T.GetConfigIDByTreeID, tree)
      if ok and config then out[#out + 1] = { tree = tree, config = config } end
    end
  end
  return out
end

-- Ranken på Legacy-perken med den spellen (0 = inte vald), eller nil om perken inte hittas i något läsbart träd.
-- Noden letas upp en gång (nod -> entry -> definition -> spellID) och sparas sedan i Scanner.legacyNode.
Scanner.legacyNode = {}   -- spellID -> { tree, node }
function Scanner.LegacyRank(spellID)
  local T = C_Traits
  if not (T and T.GetNodeInfo) then return nil end
  local trees = Scanner.LegacyTrees()
  local function rankOf(config, node)
    local ok, info = pcall(T.GetNodeInfo, config, node)
    if not ok or type(info) ~= "table" then return nil end
    local ok2, rank = pcall(function() return (tonumber(info.activeRank) or 0) + 0 end)   -- secret values
    return ok2 and rank or nil, info
  end
  local hit = Scanner.legacyNode[spellID]
  if hit then
    for _, t in ipairs(trees) do
      if t.tree == hit.tree then return (rankOf(t.config, hit.node)) end
    end
    return nil
  end
  if not (T.GetTreeNodes and T.GetEntryInfo and T.GetDefinitionInfo) then return nil end
  for _, t in ipairs(trees) do
    local ok, nodes = pcall(T.GetTreeNodes, t.tree)
    for _, node in ipairs(ok and type(nodes) == "table" and nodes or {}) do
      local rank, info = rankOf(t.config, node)
      for _, entryID in ipairs(info and type(info.entryIDs) == "table" and info.entryIDs or {}) do
        local ok2, entry = pcall(T.GetEntryInfo, t.config, entryID)
        local defID = ok2 and type(entry) == "table" and entry.definitionID
        local ok3, d = pcall(T.GetDefinitionInfo, defID)
        if defID and ok3 and type(d) == "table" and (d.spellID == spellID or d.overriddenSpellID == spellID) then
          Scanner.legacyNode[spellID] = { tree = t.tree, node = node }
          return rank
        end
      end
    end
  end
  return nil
end

-- Är Legacy-perken bortvald (respec)? true bara när spelet säger det säkert: perkens nod har rank 0, eller (om
-- noden inte hittas) spellen är inte känd fast Legacy-träden går att läsa. nil/false = behåll.
function Scanner.LegacyGone(def)
  local id = def.spells[1][1]
  local rank = Scanner.LegacyRank(id)
  if rank then return rank == 0 end
  return #Scanner.LegacyTrees() > 0 and not Scanner.IsKnown(id)
end

-- En cooldown vars yrke karaktären inte längre har tas bort ur posten (annars står den kvar och ger notiser för
-- alltid). Samma sak för en Legacy-perk som valts bort (Scanner.LegacyGone). Försiktigt: aldrig vid in- eller
-- utloggning (datan är inte alltid laddad då), och först när två läsningar med CONFIRM sekunder emellan säger samma sak.
Scanner.CONFIRM = 10
Scanner.missing = {}   -- cdKey -> första gången yrket saknades (den här sessionen)
local defByKey = {}
for _, def in ipairs(ns.COOLDOWNS) do defByKey[def.key] = def end

-- Ett föremål (Salt Shaker) ligger kvar i väskan när yrket är borta och går fortfarande att läsa, men inte att
-- använda: där räknas bara yrket, inte att föremålet hittades.
-- Returnerar antal borttagna och om något väntar på en andra läsning.
function Scanner.DropUnlearned(rec, found, reason, now)
  local live = reason ~= "login" and reason ~= "logout"
  local have = live and Scanner.Professions() or nil
  local dropped, waiting = 0, false
  for cdKey in pairs(rec.cds) do
    local def = defByKey[cdKey]
    local gone = have and def and (def.item or not found[cdKey]) and (tonumber(def.profession) or 0) > 0 and not have[def.profession]
    if live and def and def.legacy and not found[cdKey] then gone = Scanner.LegacyGone(def) end
    if not gone then
      Scanner.missing[cdKey] = nil
    elseif not Scanner.missing[cdKey] then
      Scanner.missing[cdKey] = now
      waiting = true
    elseif now - Scanner.missing[cdKey] >= Scanner.CONFIRM then
      rec.cds[cdKey] = nil
      Scanner.missing[cdKey] = nil
      dropped = dropped + 1
    else
      waiting = true
    end
  end
  return dropped, waiting
end

-- Sekunder kvar från ett (start, duration)-par i GetTime-tid. GetTime räknar millisekunder sedan datorn startade,
-- i 32 bitar: en cooldown som startade före en omstart av datorn rapporteras som start + 2^32 ms, alltså
-- ~49,7 dagar fram i tiden (sågs hos en användare 2026-12-01: "50d 13h" kvar på Salt Shaker). Ett start som
-- ligger mer än ett dygn fram dras därför tillbaka ett varv. Negativt start är en giltig tid före omstarten.
function Scanner.Left(start, duration, t)
  if start == 0 or duration <= 1.5 then return 0 end   -- 1.5 s = global cooldown
  t = t or GetTime()
  if start > t + 86400 then start = start - Store.WRAP end
  return math.max(0, start + duration - t)
end

-- Sekunder kvar enligt spell-API:t, eller nil om det inte gick att läsa.
function Scanner.SpellRemaining(spellID)
  local start, duration
  if C_Spell and C_Spell.GetSpellCooldown then
    local ok, info = call(C_Spell.GetSpellCooldown, spellID)
    if ok and type(info) == "table" then start, duration = info.startTime, info.duration end
  elseif GetSpellCooldown then
    local ok, s, d = call(GetSpellCooldown, spellID)
    if ok then start, duration = s, d end
  end
  local ok, remaining = pcall(function()   -- "secret values" i 12.x kan inte räknas med
    if type(start) ~= "number" or type(duration) ~= "number" then return nil end
    return Scanner.Left(start, duration)
  end)
  if ok then return remaining end
  return nil
end

-- Sekunder kvar enligt recept-API:t (yrkesfönstret öppet), plus om receptet är lärt. nil = gick inte att läsa.
function Scanner.RecipeRemaining(spellID)
  local T = C_TradeSkillUI
  if not T or not T.GetRecipeCooldown then return nil end
  local learned
  if T.GetRecipeInfo then
    local ok, info = call(T.GetRecipeInfo, spellID)
    if ok and type(info) == "table" then learned = info.learned and true or false end
  end
  if learned == false then return nil, false end
  local ok, cd = call(T.GetRecipeCooldown, spellID)
  if not ok then return nil, learned end
  return math.max(0, tonumber(cd) or 0), learned
end

function Scanner.ItemRemaining(itemID)
  local count = 0
  if C_Item and C_Item.GetItemCount then
    local ok, n = call(C_Item.GetItemCount, itemID, true)
    if ok then count = tonumber(n) or 0 end
  end
  if count <= 0 then return nil end
  local fn = (C_Container and C_Container.GetItemCooldown) or (C_Item and C_Item.GetItemCooldown)
  if not fn then return nil end
  local ok, start, duration = call(fn, itemID)
  if not ok then return nil end
  if type(start) == "table" then start, duration = start.startTime, start.duration end
  if type(start) ~= "number" or type(duration) ~= "number" then return nil end
  local ok, left = pcall(Scanner.Left, start, duration)
  if ok then return left end
  return nil
end

-- Realm: GetRealmName, annars GetNormalizedRealmName. På Forever live är båda tomma
-- (probe 2026-11-23), och då blir nyckeln bara namnet.
function Scanner.Realm()
  for _, fn in ipairs({ GetRealmName, GetNormalizedRealmName }) do
    local ok, r = pcall(fn)
    if ok and type(r) == "string" and r ~= "" then return r end
  end
  -- UnitFullName används inte: på Forever är dess andra värde efternamnet, inte realm (probe 2026-11-23).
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

-- Hämtar (eller skapar) den inloggade karaktärens post.
local function playerRecord(create)
  local db = ns.db
  local key, name, realm = Scanner.PlayerKey()
  local rec = db.chars[key]
  if not rec and create then
    rec = { name = name, realm = realm, cds = {} }
    db.chars[key] = rec
  end
  if rec then
    local class = UnitClass and select(2, UnitClass("player"))
    rec.class = class or rec.class
    rec.faction = (UnitFactionGroup and UnitFactionGroup("player")) or rec.faction
    rec.account = db.account.id
    rec.accountLabel = db.account.label
  end
  return rec, key
end

-- "0 kvar" mot en sparad tid som ligger i framtiden: spelet svarar ibland 0 en kort stund (strax efter inloggning
-- eller laddskärm, sågs 2026-12-20: Salt Shaker med två dygn kvar gav "Cooldowns ready"). Därför godtas nollan
-- först när den har stått sig i ZERO_CONFIRM sekunder, och aldrig vid in- eller utloggning. Recept-API:t
-- (yrkesfönstret öppet, sure) är pålitligt och godtas direkt.
Scanner.ZERO_CONFIRM = 30
Scanner.zero = {}   -- cdKey -> första gången nollan lästes (den här sessionen)
function Scanner.ConfirmZero(cdKey, sure, reason, now)
  if sure then Scanner.zero[cdKey] = nil return true end
  if reason == "login" or reason == "logout" then return false end
  local first = Scanner.zero[cdKey]
  if not first then Scanner.zero[cdKey] = now return false end
  if now - first < Scanner.ZERO_CONFIRM then return false end
  Scanner.zero[cdKey] = nil
  return true
end

-- Får ett föremåls cooldown läggas till på en karaktär som inte redan har den? Bara när yrket säkert finns, annars
-- kom Salt Shaker tillbaka vid nästa läsning efter att DropUnlearned tagit bort den. Utan yrkes-API: som förut.
function Scanner.ItemUsable(def)
  if not GetProfessions or not GetProfessionInfo then return true end
  local have = Scanner.Professions()
  return have ~= nil and have[def.profession] == true
end

-- Läser alla grupper. reason: "login", "logout", "spell", "tradeskill", "cast", "manual", "recheck".
function Scanner.Scan(reason)
  local db = ns.db
  if not db then return end
  local now = ns.Now()
  local tradeskillOpen = Scanner.tradeskillOpen
  local found = {}   -- cdKey -> { expiresAt, spellID, trusted }
  local saved = db.chars[(Scanner.PlayerKey())]
  for _, def in ipairs(ns.COOLDOWNS) do
    if def.item then
      local r = Scanner.ItemRemaining(def.item)
      if r and not (saved and saved.cds[def.key]) and not Scanner.ItemUsable(def) then r = nil end
      if r then found[def.key] = { expiresAt = r > 0 and math.floor(now + r) or 0, spellID = def.spells[1][1], trusted = true } end
    else
      local knownIDs = {}
      for _, s in ipairs(def.spells) do
        local id = s[1]
        local known = Scanner.IsKnown(id)
        -- Legacy-perkar har en egen kategori: en pågående cooldown betyder att karaktären har perken, även om
        -- IsPlayerSpell inte känner igen den (inte verifierat i spelet)
        -- ...men inte när perkens nod säger rank 0: efter en respec löper cooldownen kvar på en perk som är borta
        if not known and def.legacy and (Scanner.SpellRemaining(id) or 0) > 0 and Scanner.LegacyRank(id) ~= 0 then known = true end
        local rr, learned
        if tradeskillOpen then rr, learned = Scanner.RecipeRemaining(id) end
        if (known or learned) and #def.spells > 1 then knownIDs[#knownIDs + 1] = id end
        if (known or learned) and not found[def.key] then
          local r, trusted = rr, rr ~= nil
          if r == nil then
            r = Scanner.SpellRemaining(id)
            trusted = (r or 0) > 0 or db.probe.spellApiWorks == true
            if (r or 0) > 0 then db.probe.spellApiWorks = true end
          end
          if r then
            found[def.key] = { expiresAt = r > 0 and math.floor(now + r) or 0, spellID = id, trusted = trusted, sure = rr ~= nil }
          else
            found[def.key] = found[def.key] or { known = true, spellID = id }
          end
          -- alla spells i gruppen delar timer: tiden läses från första kända; resten bara för "kända recept"
        end
      end
      if found[def.key] and #knownIDs > 0 then found[def.key].knownIDs = knownIDs end
      if found[def.key] and def.essences then found[def.key].maxed = Scanner.Tradeskills() end
    end
  end

  local rec, key = playerRecord(next(found) ~= nil)
  if not rec then return end
  local changed, zeroWaiting = false, false
  for cdKey, v in pairs(found) do
    local old = rec.cds[cdKey]
    -- -1 = känd men okänd tid (inget API svarade): visas som "Unknown", inte som klar
    local new = old and { expiresAt = old.expiresAt, spellID = old.spellID, estimate = old.estimate, known = old.known,
      maxed = old.maxed }
      or { expiresAt = -1, spellID = v.spellID }
    if v.knownIDs then new.known = v.knownIDs end
    if v.maxed ~= nil then new.maxed = v.maxed end
    if v.expiresAt then
      local oldFuture = old and (tonumber(old.expiresAt) or 0) > now
      local zeroOk = false
      if v.expiresAt > 0 or not oldFuture then
        Scanner.zero[cdKey] = nil
      elseif v.trusted then
        zeroOk = Scanner.ConfirmZero(cdKey, v.sure, reason, now)
        if not zeroOk and reason ~= "login" and reason ~= "logout" then zeroWaiting = true end
      end
      -- redan klar och spelet säger "0 kvar": behåll tiden den blev klar. Den är cooldownens märke i pop-upens
      -- "sett" (Alerts.Fresh); skrevs 0 över den såg en stängd pop-up ny ut när karaktären loggade in.
      local keepReady = v.expiresAt == 0 and old and (tonumber(old.expiresAt) or 0) > 0 and not oldFuture
      if keepReady then
        new.estimate = nil
      elseif v.expiresAt > 0 or zeroOk or not oldFuture then
        new.expiresAt, new.estimate = v.expiresAt, nil
      end
      new.spellID = v.spellID
    end
    if not old or old.expiresAt ~= new.expiresAt or old.estimate ~= new.estimate or old.spellID ~= new.spellID
      or Store.KnownFlag(old.known) ~= Store.KnownFlag(new.known) or old.maxed ~= new.maxed then
      changed = true
    end
    rec.cds[cdKey] = new
  end
  local dropped, waiting = Scanner.DropUnlearned(rec, found, reason, now)
  if dropped > 0 then changed = true end
  if waiting and C_Timer and C_Timer.After then
    ns.Debounce("ScanGone", Scanner.CONFIRM + 1, function() Scanner.Scan("recheck") end)
  end
  if zeroWaiting and C_Timer and C_Timer.After then
    ns.Debounce("ScanZero", Scanner.ZERO_CONFIRM + 1, function() Scanner.Scan("recheck") end)
  end
  rec.updatedAt = now
  -- Bylund Forever: t är postens tid i synken och rör sig bara när innehållet ändras (annars blir kontona aldrig lika)
  if changed or not rec.t then rec.t = now end
  db.lastScan = { at = now, reason = reason, char = key }
  if ns.Probe then ns.Probe.AfterScan(reason, found) end
  ns.UpdateExport()
  if changed then
    ns:Fire("DataChanged")
    if ns.Comm and reason ~= "logout" then ns.Comm.OnLocalChange() end
  end
  ns:Fire("Scanned", reason)
end

-- Direkt efter ett kast: uppskatta tiden från datan tills API:t svarar.
function Scanner.OnCast(spellID)
  local hit = bySpell[spellID]
  if not hit then return end
  local rec = playerRecord(true)
  local now = ns.Now()
  local old = rec.cds[hit.def.key]
  rec.cds[hit.def.key] = { expiresAt = math.floor(now + hit.seconds), spellID = spellID, estimate = true, known = old and old.known,
    maxed = old and old.maxed }
  rec.updatedAt, rec.t = now, now
  ns.UpdateExport()
  ns:Fire("DataChanged")
  if ns.Comm then ns.Comm.OnLocalChange() end
  if C_Timer and C_Timer.After then C_Timer.After(1.5, function() Scanner.Scan("cast") end) end
end

function Scanner.OnEvent(event, ...)
  if event == "UNIT_SPELLCAST_SUCCEEDED" then
    local unit, _, spellID = ...
    if unit == "player" then Scanner.OnCast(spellID) end
  elseif event == "TRADE_SKILL_SHOW" then
    Scanner.tradeskillOpen = true
    ns.Debounce("ScanTS", 1, function() Scanner.Scan("tradeskill") end)
  elseif event == "TRADE_SKILL_LIST_UPDATE" then
    if Scanner.tradeskillOpen then ns.Debounce("ScanTS", 1, function() Scanner.Scan("tradeskill") end) end
  elseif event == "TRADE_SKILL_CLOSE" then
    Scanner.tradeskillOpen = false
  else  -- SPELL_UPDATE_COOLDOWN, BAG_UPDATE_COOLDOWN, SKILL_LINES_CHANGED: kommer ofta, så samla ihop
    ns.Debounce("Scan", 2, function() Scanner.Scan("spell") end)
  end
end
