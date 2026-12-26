local ADDON, ns = ...
-- Store: ren Lua utan spel-API (all tid skickas in), så den kan testas med lupa och användas av synken.
--
-- All data som delas mellan konton ligger i ett "dataset" som en modul registrerar (Store.Register):
--   kind = "snap"  ögonblicksbild: en post per karaktär, nyast vinner (Snap.lua)
--   kind = "log"   logg: poster med löpnummer per karaktär, bara ägarkontot skriver (Log.lua)
-- Ett dataset beskriver sina fält (def.fields), så lagring och synk inte behöver känna till innehållet:
--   fields = { { "name", "s" }, { "level", "n" }, { "resting", "b" } }    s = text, n = tal, b = sant/falskt
-- På tråden blir en post fältens värden i ordning, åtskilda av ",". Fält kan läggas till sist utan att äldre
-- versioner går sönder (okända fält hoppas över, saknade blir nil).
-- Ett dataset med eget format sätter def.encode(rec) -> text och def.decode(text) -> post eller nil i stället
-- (texten får inte innehålla radbrytning).
local Store = {}
ns.Store = Store

Store.datasets = {}   -- [namn] = def
Store.order = {}      -- namn i registreringsordning (samma på alla konton med samma version)

function Store.Register(def)
  assert(type(def) == "table" and type(def.name) == "string" and (def.kind == "snap" or def.kind == "log"), "bad dataset")
  assert(not def.name:find("[;,=\n]"), "bad dataset name")
  if not Store.datasets[def.name] then Store.order[#Store.order + 1] = def.name end
  def.fields = def.fields or {}
  Store.datasets[def.name] = def
  return def
end

-- ---------------------------------------------------------------- namn och nycklar
-- Forever: en karaktär heter "Förnamn Efternamn" och realms finns inte. Nyckeln är hela namnet.
function Store.CharKey(name) return tostring(name) end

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

-- ---------------------------------------------------------------- text
-- %XX för tecken som har betydelse i radformaten
function Store.Esc(s)
  return (tostring(s == nil and "" or s):gsub("[%%;,=:|\r\n]", function(c) return ("%%%02X"):format(c:byte()) end))
end
function Store.Unesc(s)
  return (tostring(s or ""):gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end))
end

-- Delar på sep; högst `max` delar (resten hamnar i den sista), så en nyttolast får innehålla sep.
function Store.Split(s, sep, max)
  local out, i = {}, 1
  while true do
    local j = (not max or #out < max - 1) and s:find(sep, i, true) or nil
    if not j then out[#out + 1] = s:sub(i); return out end
    out[#out + 1] = s:sub(i, j - 1)
    i = j + 1
  end
end

local function num(v)
  if type(v) ~= "number" then return "" end
  if v == math.floor(v) and math.abs(v) < 1e15 then return ("%d"):format(v) end
  return (("%.4f"):format(v):gsub("0+$", ""):gsub("%.$", ""))
end
Store.Num = num

-- Post -> nyttolast enligt def.fields. Tomma fält i slutet skrivs inte.
function Store.Encode(def, rec)
  if def.encode then return def.encode(rec) end
  local out, last = {}, 0
  for i, f in ipairs(def.fields) do
    local v = rec[f[1]]
    local s = ""
    if f[2] == "n" then s = num(v)
    elseif f[2] == "b" then s = (v == true and "1") or (v == false and "0") or ""
    elseif v ~= nil then s = Store.Esc(v) end
    out[i] = s
    if s ~= "" then last = i end
  end
  return table.concat(out, ",", 1, last)
end

function Store.Decode(def, payload)
  if def.decode then return def.decode(tostring(payload or "")) end
  local rec = {}
  local parts = Store.Split(tostring(payload or ""), ",")
  for i, f in ipairs(def.fields) do
    local s = parts[i]
    if s ~= nil and s ~= "" then
      if f[2] == "n" then rec[f[1]] = tonumber(s)
      elseif f[2] == "b" then rec[f[1]] = s == "1"
      else rec[f[1]] = Store.Unesc(s) end
    end
  end
  return rec
end

-- Kort kontrollsumma av en text (djb2, 32 bitar) som 8 hex-tecken: säger om två konton har samma data.
function Store.Hash(text)
  local h = 5381
  for i = 1, #text do h = (h * 33 + text:byte(i)) % 4294967296 end
  return ("%08x"):format(h)
end

-- Delar en text i bitar om högst size byte.
function Store.Chunk(text, size)
  local out = {}
  text = tostring(text or "")
  if text == "" then return { "" } end
  for i = 1, #text, size do out[#out + 1] = text:sub(i, i + size - 1) end
  return out
end

-- Slumpat konto-id (8 hex-tecken). rand = function(n) -> 1..n
function Store.NewAccountId(rand)
  local t = {}
  for i = 1, 8 do t[i] = ("%x"):format(rand(16) - 1) end
  return table.concat(t)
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

-- ---------------------------------------------------------------- karaktärer
-- Det inbyggda datasetet "char": vem karaktären är. Alla andra dataset nycklas på samma namn.
Store.CHAR = Store.Register({
  name = "char", kind = "snap",
  fields = { { "name", "s" }, { "class", "s" }, { "faction", "s" }, { "account", "s" }, { "accountLabel", "s" }, { "level", "n" } },
  -- kontots namn och "senast sedd" följer med karaktärsposten
  onMerge = function(db, key, rec)
    -- samma konto under ett äldre id (Import.Aliases): skriv om till det riktiga
    local canon = db.alias and db.alias[rec.account or ""]
    if canon then rec.account = canon end
    if rec.account and rec.account ~= "" then
      db.accounts = db.accounts or {}
      local a = db.accounts[rec.account] or {}
      db.accounts[rec.account] = a
      if rec.accountLabel and rec.accountLabel ~= "" then a.label = rec.accountLabel end
      a.lastSeen = math.max(tonumber(a.lastSeen) or 0, tonumber(rec.t) or 0)
    end
  end,
})

-- "Glömd": en karaktär som tagits bort i Characters (Forget.lua, datasetet "forgot"). Poster för den som inte är
-- nyare än glömskan tas inte emot, så den inte kommer tillbaka via synken. Loggar den in igen får den nya poster
-- med senare tid och finns då igen.
function Store.Forgotten(db, key, t)
  local f = db.snap and db.snap.forgot and db.snap.forgot[key]
  return f ~= nil and (tonumber(t) or 0) <= (tonumber(f.t) or 0)
end

-- Karaktärer som lista för UI: { key, char }, sorterad på konto och namn. opts.hidden = { [key] = true }.
function Store.Chars(db, opts)
  local out = {}
  for key, ch in pairs((db.snap or {}).char or {}) do
    if not (opts and opts.hidden and opts.hidden[key]) then out[#out + 1] = { key = key, id = key, char = ch } end
  end
  table.sort(out, function(a, b)
    local aa, ab = a.char.account or "", b.char.account or ""
    if aa ~= ab then return aa < ab end
    return a.key < b.key
  end)
  return out
end
