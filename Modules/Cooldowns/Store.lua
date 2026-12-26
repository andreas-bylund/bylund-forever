local ADDON, root = ...
local ns = root.CD   -- modulens namnrymd (Modules\Module.lua); koden nedan kommer från CraftCooldowns
-- Store: ren Lua utan spel-API (all tid skickas in), så den kan testas med lupa och användas av synken.
--
-- En karaktärspost (db.chars[key]):
--   { name, realm, class, faction, account = id, accountLabel, updatedAt = servertid,
--     cds = { [cdKey] = { expiresAt = servertid (0 = klar), spellID, estimate = true|nil } } }
-- Ihopslagning: per karaktär vinner posten med högst updatedAt (samma regel i Comm och i filsynk-skriptet).
-- Radformat för synk (en rad per karaktär, < 255 byte för vanliga namn):
--   v1;name;realm;class;faction;account;accountLabel;updatedAt;cdKey=expiresAt:spellID[:e],...
local Store = {}
ns.Store = Store

Store.LINE_VERSION = "v1"

-- Forever: en karaktär heter "Förnamn Efternamn" och realms finns inte (GetRealmName() == "", probe 2026-11-23).
-- Nyckeln blir då hela namnet. Retail-realms finns kvar som "Namn-Realm" för säkerhets skull.
function Store.CharKey(name, realm)
  if realm == nil or realm == "" then return tostring(name) end
  return tostring(name) .. "-" .. tostring(realm)
end

-- Förnamn + efternamn som en sträng (UnitNameUnmodified ger dem som två värden). sep = Blizzards avgränsare.
function Store.FullName(first, surname, sep)
  if type(first) ~= "string" or first == "" then return nil end
  if type(surname) ~= "string" or surname == "" then return first end
  sep = sep or " "
  local tail = sep .. surname
  if first:sub(-#tail) == tail then return first end
  return first .. tail
end

-- "Förnamn-Efternamn" (länk/whisper-formen) eller extra mellanslag -> "Förnamn Efternamn"
function Store.NormalizeName(name)
  if type(name) ~= "string" then return nil end
  name = name:gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
  if name == "" then return nil end
  if not name:find(" ", 1, true) then
    local first, surname = name:match("^([^%-]+)%-([^%-]+)$")
    if first then return first .. " " .. surname end
  end
  return name
end

-- v0.1.0/v0.1.1 sparade bara förnamnet (nyckel "Bylund-" eller "Bylund"), så alla "Bylund X" krockade.
-- Sådana poster går inte att reda ut och tas bort; nästa skanning skapar dem igen med hela namnet.
function Store.DropAmbiguous(db)
  local dropped = 0
  for key, rec in pairs(db.chars or {}) do
    if key:sub(-1) == "-" or (type(rec) == "table" and type(rec.name) == "string" and not rec.name:find(" ", 1, true)
      and (rec.realm or "") == "") then
      db.chars[key] = nil
      dropped = dropped + 1
    end
  end
  for _, set in ipairs({ db.hidden or {}, db.trusted or {} }) do
    for key in pairs(set) do if key:sub(-1) == "-" then set[key] = nil end end
  end
  return dropped
end

-- %XX för tecken som har betydelse i radformatet
local function esc(s)
  return (tostring(s or ""):gsub("[%%;,=:|\r\n]", function(c) return ("%%%02X"):format(c:byte()) end))
end
local function unesc(s)
  return (s:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end))
end

local function split(s, sep)
  local out, i = {}, 1
  while true do
    local j = s:find(sep, i, true)
    if not j then out[#out + 1] = s:sub(i); return out end
    out[#out + 1] = s:sub(i, j - 1)
    i = j + 1
  end
end

function Store.Serialize(rec)
  local cds = {}
  local keys = {}
  for k in pairs(rec.cds or {}) do keys[#keys + 1] = k end
  table.sort(keys)
  for _, k in ipairs(keys) do
    local c = rec.cds[k]
    cds[#cds + 1] = ("%s=%d:%d%s%s%s"):format(esc(k), math.floor(tonumber(c.expiresAt) or 0), tonumber(c.spellID) or 0,
      c.estimate and ":e" or "", Store.KnownFlag(c.known), Store.MaxedFlag(c.maxed))
  end
  return table.concat({
    Store.LINE_VERSION, esc(rec.name), esc(rec.realm), esc(rec.class), esc(rec.faction), esc(rec.account),
    esc(rec.accountLabel), tostring(math.floor(tonumber(rec.updatedAt) or 0)), table.concat(cds, ","),
  }, ";")
end

-- Returnerar post eller nil, felorsak
function Store.Deserialize(line)
  if type(line) ~= "string" then return nil, "not a string" end
  line = line:gsub("[\r\n]+$", "")
  local f = split(line, ";")
  if f[1] ~= Store.LINE_VERSION then return nil, "unknown version" end
  if #f ~= 9 then return nil, "wrong field count" end
  local rec = {
    name = unesc(f[2]), realm = unesc(f[3]), class = unesc(f[4]), faction = unesc(f[5]),
    account = unesc(f[6]), accountLabel = unesc(f[7]), updatedAt = tonumber(f[8]), cds = {},
  }
  if rec.name == "" or not rec.updatedAt then return nil, "missing name or time" end
  for _, v in ipairs(f[9] ~= "" and split(f[9], ",") or {}) do
    local k, exp, sp, rest = v:match("^([^=]+)=(%-?%d+):(%d+)(.*)$")
    if not k then return nil, "bad cooldown " .. v end
    local c = { expiresAt = tonumber(exp), spellID = tonumber(sp) }
    -- flaggor: ":e" = uppskattning, ":k17187.17559" = kända recept i gruppen (v0.5.0), ":m1"/":m0" = alla yrken
    -- 300 eller inte (Dedicated Study, v0.7.0); okända flaggor hoppas över
    for flag in rest:gmatch(":([^:]*)") do
      if flag == "e" then c.estimate = true
      elseif flag == "m1" then c.maxed = true
      elseif flag == "m0" then c.maxed = false
      elseif flag:match("^k[%d%.]+$") then
        c.known = {}
        for id in flag:gmatch("%d+") do c.known[#c.known + 1] = tonumber(id) end
      end
    end
    if rest ~= "" and not rest:match("^:") then return nil, "bad cooldown " .. v end
    rec.cds[unesc(k)] = c
  end
  return rec
end

-- Kända recept som flagga: { 17559, 17187 } -> ":k17187.17559" (sorterat), tomt/nil -> "".
function Store.KnownFlag(known)
  if type(known) ~= "table" or #known == 0 then return "" end
  local t = {}
  for i, id in ipairs(known) do t[i] = tonumber(id) or 0 end
  table.sort(t)
  return ":k" .. table.concat(t, ".")
end

-- Dedicated Study: true -> ":m1", false -> ":m0", nil (okänt) -> "".
function Store.MaxedFlag(maxed)
  if maxed == true then return ":m1" end
  if maxed == false then return ":m0" end
  return ""
end

local function copyRec(rec)
  local c = {}
  for k, v in pairs(rec) do if k ~= "cds" then c[k] = v end end
  c.cds = {}
  for k, v in pairs(rec.cds or {}) do c.cds[k] = { expiresAt = v.expiresAt, spellID = v.spellID, estimate = v.estimate, known = v.known,
    maxed = v.maxed } end
  return c
end

-- v0.1.2–0.2.0 tog realm från UnitFullName, som på Forever ger efternamnet ("Bylund Priest", realm "Priest",
-- nyckel "Bylund Priest-Priest"). Realm som bara upprepar efternamnet är ingen realm.
function Store.CleanRealm(name, realm)
  if type(name) == "string" and type(realm) == "string" and realm ~= "" and name:sub(-(#realm + 1)) == " " .. realm then
    return ""
  end
  return realm
end

-- Flyttar sådana poster (och trusted/hidden/pending-nycklar) till rätt nyckel. Nyast vinner, "manual" går före "auto".
function Store.FixSurnameRealm(db)
  local moved = 0
  local fix = {}   -- samlas först: nya nycklar får inte läggas till under pairs()
  for key, rec in pairs(db.chars or {}) do
    if Store.CleanRealm(rec.name, rec.realm) ~= rec.realm then fix[#fix + 1] = key end
  end
  for _, key in ipairs(fix) do
    local rec = db.chars[key]
    db.chars[key] = nil
    rec.realm = ""
    local want = Store.CharKey(rec.name, "")
    local other = db.chars[want]
    if not other or (tonumber(other.updatedAt) or 0) < (tonumber(rec.updatedAt) or 0) then db.chars[want] = rec end
    moved = moved + 1
  end
  local function fixKey(key)
    local name, realm = key:match("^(.+)%-([^%-]+)$")
    if name and Store.CleanRealm(name, realm) == "" then return name end
    return nil
  end
  for _, set in ipairs({ db.trusted or {}, db.hidden or {}, db.pending or {} }) do
    local renames = {}
    for key in pairs(set) do
      local fixed = fixKey(key)
      if fixed then renames[key] = fixed end
    end
    for old, new in pairs(renames) do
      local v = set[old]
      set[old] = nil
      if set[new] == nil or v == "manual" then set[new] = v end
    end
  end
  return moved
end

-- Ett varv av GetTime (2^32 ms, ~49,7 dagar), se Scanner.Left. Versioner före 0.7.2 sparade cooldowns som
-- startat före en omstart av datorn ett varv för sent. En tid som ligger längre fram än cooldownen kan vara
-- (plus en timmes marginal) dras tillbaka ett varv, om den då blir rimlig. Gäller sparat och synkat.
Store.WRAP = 2 ^ 32 / 1000
local maxSeconds = {}
for _, def in ipairs(ns.COOLDOWNS or {}) do
  local m = 0
  for _, s in ipairs(def.spells) do m = math.max(m, tonumber(s[3]) or 0) end
  maxSeconds[def.key] = m
end

function Store.FixWrapped(rec, now)
  local fixed = 0
  if type(rec) ~= "table" or type(rec.cds) ~= "table" then return 0 end
  for cdKey, c in pairs(rec.cds) do
    local limit = maxSeconds[cdKey] and maxSeconds[cdKey] > 0 and now + maxSeconds[cdKey] + 3600
    local e = tonumber(c.expiresAt) or 0
    if limit and e > limit then
      local back = math.floor(e - Store.WRAP + 0.5)
      if back <= limit then c.expiresAt = back; fixed = fixed + 1 end
    end
  end
  return fixed
end

function Store.FixAllWrapped(db, now)
  local fixed = 0
  for _, rec in pairs(db.chars or {}) do fixed = fixed + Store.FixWrapped(rec, now) end
  return fixed
end

-- Slår in en post i db.chars. Returnerar true om något ändrades. opts.force skriver över oavsett tid.
function Store.Merge(db, rec, opts)
  if type(rec) ~= "table" or not rec.name then return false end
  rec.realm = Store.CleanRealm(rec.name, rec.realm)   -- poster från peers med v0.2.0
  db.chars = db.chars or {}
  local key = Store.CharKey(rec.name, rec.realm)
  local old = db.chars[key]
  if old and not (opts and opts.force) and (tonumber(old.updatedAt) or 0) >= (tonumber(rec.updatedAt) or 0) then
    return false
  end
  db.chars[key] = copyRec(rec)
  local clock = ns.Now or time   -- ingen klocka (testmiljön för synkskriptet): hoppa över
  if clock then Store.FixWrapped(db.chars[key], clock()) end   -- peer med en version före 0.7.2
  if rec.account and rec.account ~= "" then
    db.accounts = db.accounts or {}
    local a = db.accounts[rec.account] or {}
    db.accounts[rec.account] = a
    if rec.accountLabel and rec.accountLabel ~= "" then a.label = rec.accountLabel end
    a.lastSeen = math.max(tonumber(a.lastSeen) or 0, tonumber(rec.updatedAt) or 0)
  end
  return true
end

-- Hela db.chars som text, en rad per karaktär (sorterat, så filen bara ändras när datan gör det).
function Store.BuildExport(db)
  local keys = {}
  for k in pairs(db.chars or {}) do keys[#keys + 1] = k end
  table.sort(keys)
  local lines = {}
  for _, k in ipairs(keys) do lines[#lines + 1] = Store.Serialize(db.chars[k]) end
  return table.concat(lines, "\n")
end

-- Läser rader (export- eller synkfil). Returnerar antal ändrade karaktärer och antal trasiga rader.
-- opts.skipAccount: rader för detta konto hoppas över (det inloggade kontot är alltid färskast själv).
function Store.ImportLines(db, text, opts)
  local changed, bad = 0, 0
  if type(text) ~= "string" then return 0, 0 end
  for line in text:gmatch("[^\n]+") do
    local rec = Store.Deserialize(line)
    if not rec then
      bad = bad + 1
    elseif not (opts and opts.skipAccount and rec.account == opts.skipAccount)
      and not (opts and opts.skipKey and Store.CharKey(rec.name, rec.realm) == opts.skipKey) then
      if Store.Merge(db, rec) then
        changed = changed + 1
        if opts and opts.onMerged then opts.onMerged(rec) end
      end
    end
  end
  return changed, bad
end

-- "Ready", "45m", "5h 12m", "1d 4h"
function Store.FormatRemaining(sec)
  sec = math.floor(tonumber(sec) or 0)
  if sec <= 0 then return nil end
  if sec < 3600 then return ("%dm"):format(math.max(1, math.ceil(sec / 60))) end
  local d = math.floor(sec / 86400)
  local h = math.floor((sec % 86400) / 3600)
  local m = math.floor((sec % 3600) / 60)
  if d > 0 then return ("%dd %dh"):format(d, h) end
  return ("%dh %dm"):format(h, m)
end

-- Lista för UI: { key, char, cdKey, def, expiresAt, remaining, ready } sorterad på klar-tid (klara först).
-- defs = ns.COOLDOWNS; opts.showShort, opts.readyOnly, opts.hidden = { [charKey] = true }.
function Store.Entries(db, defs, now, opts)
  opts = opts or {}
  local byKey = {}
  for _, d in ipairs(defs or {}) do byKey[d.key] = d end
  local out = {}
  for key, ch in pairs(db.chars or {}) do
    if not (opts.hidden and opts.hidden[key]) then
      for cdKey, cd in pairs(ch.cds or {}) do
        local def = byKey[cdKey]
        if def and (opts.showShort or not def.short) then
          local exp = tonumber(cd.expiresAt) or 0
          local unknown = exp < 0   -- känd cooldown men ingen tid lästs än
          local remaining = unknown and math.huge or math.max(0, exp - now)
          local e = { key = key, char = ch, cdKey = cdKey, def = def, cd = cd, expiresAt = exp,
            remaining = remaining, ready = not unknown and remaining <= 0, unknown = unknown }
          if e.ready or not opts.readyOnly then out[#out + 1] = e end
        end
      end
    end
  end
  table.sort(out, function(a, b)
    if a.remaining ~= b.remaining then return a.remaining < b.remaining end
    if a.char.name ~= b.char.name then return a.char.name < b.char.name end
    return a.cdKey < b.cdKey
  end)
  return out
end

-- Nycklar för cooldowns som blivit klara mellan två tidpunkter (för "nu klar"-notisen).
function Store.BecameReady(db, defs, from, to)
  local out = {}
  for _, e in ipairs(Store.Entries(db, defs, to, { showShort = false })) do
    local exp = tonumber(e.expiresAt) or 0
    if exp > from and exp <= to then out[#out + 1] = e end
  end
  return out
end

-- Slumpat konto-id (8 hex-tecken). rand = function(n) -> 1..n
function Store.NewAccountId(rand)
  local t = {}
  for i = 1, 8 do t[i] = ("%x"):format(rand(16) - 1) end
  return table.concat(t)
end

-- ---------------------------------------------------------------- synk (Comm.lua, M3)
-- Sammanfattning "nyckel=updatedAt" per rad: vad mottagaren redan har.
function Store.Digest(db)
  local keys = {}
  for k in pairs(db.chars or {}) do keys[#keys + 1] = k end
  table.sort(keys)
  local lines = {}
  for _, k in ipairs(keys) do lines[#lines + 1] = esc(k) .. "=" .. math.floor(tonumber(db.chars[k].updatedAt) or 0) end
  return table.concat(lines, "\n")
end

function Store.ParseDigest(text)
  local out = {}
  for line in tostring(text or ""):gmatch("[^\n]+") do
    local k, t = line:match("^(.-)=(%d+)$")
    if k then out[unesc(k)] = tonumber(t) end
  end
  return out
end

-- Poster som är nyare här än i motpartens sammanfattning (eller saknas där). skipKey: hoppa över (t.ex. motpartens
-- egen karaktär, den vet den själv bäst).
function Store.NewerThan(db, digest, skipKey)
  local out = {}
  local keys = {}
  for k in pairs(db.chars or {}) do keys[#keys + 1] = k end
  table.sort(keys)
  for _, k in ipairs(keys) do
    local rec = db.chars[k]
    if k ~= skipKey and (tonumber(rec.updatedAt) or 0) > (digest[k] or 0) then out[#out + 1] = rec end
  end
  return out
end

-- Delar en text i bitar om högst size byte.
function Store.Chunk(text, size)
  local out = {}
  text = tostring(text or "")
  if text == "" then return { "" } end
  for i = 1, #text, size do out[#out + 1] = text:sub(i, i + size - 1) end
  return out
end
