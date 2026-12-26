local ADDON, root = ...
local ns = root.RS   -- modulens namnrymd (Modules\Module.lua); koden nedan kommer från RestedAlts
-- Store: ren Lua utan spel-API (all tid skickas in), så den kan testas med lupa och användas av synken.
--
-- En karaktärspost (db.chars[key]) är en ögonblicksbild från när karaktären senast sågs:
--   { name, realm, class, faction, account = id, accountLabel, updatedAt = servertid,
--     level, xp, xpMax, rested (XP), resting (stod i inn/stad), wr (Well Rested-rank 0-5 eller nil),
--     capSeen (högsta sedda rested/xpMax över det antagna taket, eller nil), maxed (högsta nivån) }
-- Rested nu räknas fram från bilden (Store.Estimate), se PLAN.md §2.
-- Ihopslagning: per karaktär vinner posten med högst updatedAt.
-- Radformat för synk (en rad per karaktär, < 255 byte för vanliga namn):
--   v1;name;realm;class;faction;account;accountLabel;updatedAt;level;xp;xpMax;rested;resting;wr;capSeen
-- Fler fält efter capSeen hoppas över, så formatet kan växa.
local Store = {}
ns.Store = Store

Store.LINE_VERSION = "v1"
Store.FIELDS = 15

-- Classic-regler (samma tal som NaowhForever_QoL\Loot\Characters.lua): 5 % av nivån per 8 h i inn eller stad,
-- en fjärdedel utanför, tak 150 % av nivån.
Store.REST_SECONDS = 28800
Store.REST_SHARE = 0.05
Store.REST_AWAY = 0.25
Store.REST_CAP = 1.5
-- Legacy-perken Well Rested (Adventure-trädet, nod 110301, spell 1225478): 4 % snabbare och 4 % högre tak per
-- rank, 5 ranker (DB2 1.60.1.71139: 20 vid 5/5). Antagande: taket multipliceras (150 % x 1,20 = 180 %).
Store.WR_STEP = 0.04
Store.WR_MAX = 5

function Store.Bonus(rank)
  rank = math.max(0, math.min(Store.WR_MAX, tonumber(rank) or 0))
  return 1 + Store.WR_STEP * rank
end

-- Taket som andel av nivån: det antagna, eller det högsta som setts i spelet om det är högre.
-- Returnerar andelen och true om den kommer från capSeen.
function Store.CapShare(rec)
  local assumed = Store.REST_CAP * Store.Bonus(rec.wr)
  local seen = tonumber(rec.capSeen)
  if seen and seen > assumed then return seen, true end
  return assumed, false
end

-- Rested nu för en post. nil om karaktären inte samlar rested (högsta nivån) eller saknar data.
--   { rested, cap (XP), share, capShare (andel av nivån), capSeen (bool), perSec, perDay (andel av nivån per dygn),
--     full, fullAt (servertid, 0 om ingen takt), remaining (s till taket, 0 = full) }
function Store.Estimate(rec, now)
  local xpMax = tonumber(rec.xpMax) or 0
  if rec.maxed or xpMax <= 0 then return nil end
  local capShare, fromSeen = Store.CapShare(rec)
  local cap = capShare * xpMax
  local seenAt = tonumber(rec.updatedAt) or now
  local away = math.max(0, now - seenAt)
  local perSec = Store.REST_SHARE * xpMax / Store.REST_SECONDS * Store.Bonus(rec.wr) * (rec.resting and 1 or Store.REST_AWAY)
  local base = math.min(cap, math.max(0, tonumber(rec.rested) or 0))
  local rested = math.min(cap, base + perSec * away)
  local full = rested >= cap - 0.5
  local fullAt = perSec > 0 and math.floor(seenAt + (cap - base) / perSec + 0.5) or 0
  return {
    rested = rested, cap = cap, share = rested / xpMax, capShare = capShare, capSeen = fromSeen,
    perSec = perSec, perDay = perSec * 86400 / xpMax,
    full = full, fullAt = fullAt, remaining = full and 0 or math.max(1, fullAt - now),
  }
end

-- Forever: en karaktär heter "Förnamn Efternamn" och realms finns inte (GetRealmName() == "").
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

local function int(v) return ("%d"):format(math.floor((tonumber(v) or 0) + 0.5)) end

function Store.Serialize(rec)
  return table.concat({
    Store.LINE_VERSION, esc(rec.name), esc(rec.realm), esc(rec.class), esc(rec.faction), esc(rec.account),
    esc(rec.accountLabel), int(rec.updatedAt), int(rec.level), int(rec.xp), int(rec.xpMax), int(rec.rested),
    rec.resting and "1" or "0",
    rec.wr and int(rec.wr) or "",
    rec.capSeen and ("%.3f"):format(rec.capSeen) or "",
  }, ";")
end

-- Returnerar post eller nil, felorsak
function Store.Deserialize(line)
  if type(line) ~= "string" then return nil, "not a string" end
  line = line:gsub("[\r\n]+$", "")
  local f = split(line, ";")
  if f[1] ~= Store.LINE_VERSION then return nil, "unknown version" end
  if #f < Store.FIELDS then return nil, "wrong field count" end
  local rec = {
    name = unesc(f[2]), realm = unesc(f[3]), class = unesc(f[4]), faction = unesc(f[5]),
    account = unesc(f[6]), accountLabel = unesc(f[7]), updatedAt = tonumber(f[8]),
    level = tonumber(f[9]), xp = tonumber(f[10]), xpMax = tonumber(f[11]), rested = tonumber(f[12]),
    resting = f[13] == "1", wr = tonumber(f[14]), capSeen = tonumber(f[15]),
  }
  if rec.name == "" or not rec.updatedAt then return nil, "missing name or time" end
  if not (rec.level and rec.xp and rec.xpMax and rec.rested) then return nil, "missing numbers" end
  if rec.xpMax <= 0 then return nil, "no XP data" end   -- v0.1.0 skrev nollor vid utloggning
  if rec.wr then rec.wr = math.max(0, math.min(Store.WR_MAX, math.floor(rec.wr))) end
  return rec
end

local COPY = { "name", "realm", "class", "faction", "account", "accountLabel", "updatedAt", "level", "xp", "xpMax",
  "rested", "resting", "wr", "capSeen", "maxed" }
local function copyRec(rec)
  local c = {}
  for _, k in ipairs(COPY) do c[k] = rec[k] end
  return c
end

-- Slår in en post i db.chars. Returnerar true om något ändrades. opts.force skriver över oavsett tid.
-- En synkad rad bär inte "maxed": den räknas ut här från opts.maxLevel eller Store.maxLevel (sätts av Scanner).
function Store.Merge(db, rec, opts)
  if type(rec) ~= "table" or not rec.name then return false end
  db.chars = db.chars or {}
  local key = Store.CharKey(rec.name, rec.realm)
  local old = db.chars[key]
  if old and not (opts and opts.force) and (tonumber(old.updatedAt) or 0) >= (tonumber(rec.updatedAt) or 0) then
    return false
  end
  local new = copyRec(rec)
  local maxLevel = (opts and opts.maxLevel) or Store.maxLevel
  if new.maxed == nil and maxLevel and new.level then new.maxed = new.level >= maxLevel or nil end
  db.chars[key] = new
  if rec.account and rec.account ~= "" then
    db.accounts = db.accounts or {}
    local a = db.accounts[rec.account] or {}
    db.accounts[rec.account] = a
    if rec.accountLabel and rec.accountLabel ~= "" then a.label = rec.accountLabel end
    a.lastSeen = math.max(tonumber(a.lastSeen) or 0, tonumber(rec.updatedAt) or 0)
  end
  return true
end

-- v0.1.0 läste XP vid PLAYER_LOGOUT, då API:t svarar med nollor. Sådana poster (nivå men xpMax 0) tas bort; de
-- skapas igen vid nästa inloggning eller synk. Returnerar antalet.
function Store.DropBad(db)
  local n = 0
  for key, rec in pairs(db.chars or {}) do
    if type(rec) ~= "table" or (rec.level and (tonumber(rec.xpMax) or 0) <= 0) then
      db.chars[key] = nil
      n = n + 1
    end
  end
  return n
end

-- Läser rader. Returnerar antal ändrade karaktärer och antal trasiga rader.
-- opts.skipAccount / opts.skipKey: hoppas över (det inloggade är alltid färskast själv).
function Store.ImportLines(db, text, opts)
  local changed, bad = 0, 0
  if type(text) ~= "string" then return 0, 0 end
  for line in text:gmatch("[^\n]+") do
    local rec = Store.Deserialize(line)
    if not rec then
      bad = bad + 1
    elseif not (opts and opts.skipAccount and rec.account == opts.skipAccount)
      and not (opts and opts.skipKey and Store.CharKey(rec.name, rec.realm) == opts.skipKey) then
      if Store.Merge(db, rec, opts) then
        changed = changed + 1
        if opts and opts.onMerged then opts.onMerged(rec) end
      end
    end
  end
  return changed, bad
end

-- "45m", "5h 12m", "1d 4h"; nil vid 0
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

-- 1.18 -> "118%"
function Store.Percent(share) return ("%d%%"):format(math.floor((tonumber(share) or 0) * 100 + 0.5)) end

-- Lista för UI: { key, char, est (Store.Estimate eller nil), maxed, full, remaining } sorterad på tid till taket
-- (fulla först, högsta nivån sist). opts.hidden = { [key] = true }, opts.hideMaxed.
function Store.Entries(db, now, opts)
  opts = opts or {}
  local out = {}
  for key, ch in pairs(db.chars or {}) do
    if not (opts.hidden and opts.hidden[key]) and ch.level and (tonumber(ch.xpMax) or 0) > 0 then
      local est = Store.Estimate(ch, now)
      if est or not opts.hideMaxed then
        out[#out + 1] = { key = key, id = key, char = ch, est = est, maxed = est == nil,
          full = est ~= nil and est.full, remaining = est and est.remaining or math.huge }
      end
    end
  end
  table.sort(out, function(a, b)
    if a.remaining ~= b.remaining then return a.remaining < b.remaining end
    return a.char.name < b.char.name
  end)
  return out
end

-- Karaktärer som slog i taket mellan två tidpunkter (för "nu full"-notisen).
function Store.BecameFull(db, from, to, opts)
  local out = {}
  for _, e in ipairs(Store.Entries(db, to, opts)) do
    if e.full and e.est.fullAt > from and e.est.fullAt <= to then out[#out + 1] = e end
  end
  return out
end

-- Slumpat konto-id (8 hex-tecken). rand = function(n) -> 1..n
function Store.NewAccountId(rand)
  local t = {}
  for i = 1, 8 do t[i] = ("%x"):format(rand(16) - 1) end
  return table.concat(t)
end

-- ---------------------------------------------------------------- synk (Comm.lua)
-- Sammanfattning "nyckel=updatedAt" per rad: vad mottagaren redan har.
function Store.Digest(db)
  local keys = {}
  for k in pairs(db.chars or {}) do keys[#keys + 1] = k end
  table.sort(keys)
  local lines = {}
  for _, k in ipairs(keys) do lines[#lines + 1] = esc(k) .. "=" .. int(db.chars[k].updatedAt) end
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
    if k ~= skipKey and rec.level and (tonumber(rec.updatedAt) or 0) > (digest[k] or 0) then out[#out + 1] = rec end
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
