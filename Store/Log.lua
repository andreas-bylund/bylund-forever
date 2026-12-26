local ADDON, ns = ...
-- Log: loggar som bara växer (ledger, guldhistorik, historiklistorna).
--   db.log[dataset][key] = { list = { post, ... } }   sorterad på post.s
--   post = { s = löpnummer (1, 2, 3 ... per karaktär och dataset), t = servertid, ...datasetets fält }
-- Bara kontot som äger karaktären skapar poster (Log.Append), så löpnumren krockar inte. De andra kontona tar in
-- dem (Log.Insert) i vilken ordning som helst: synken skickar nyast först, så det kan finnas luckor en stund.
-- Vad ett konto har beskrivs därför som intervall, "1-40,55-90".
-- Rad på tråden:  L;dataset;key;s;t;nyttolast
-- def.keep (sekunder): äldre poster rensas (Log.Prune) och skickas eller tas inte emot.
local Store = ns.Store
local Log = {}
ns.Log = Log

local function tbl(db, ds, key, create)
  db.log = db.log or {}
  local d = db.log[ds]
  if not d then
    if not create then return nil end
    d = {}; db.log[ds] = d
  end
  local l = d[key]
  if not l and create then l = { list = {} }; d[key] = l end
  if l and not l.list then l.list = {} end
  return l
end

function Log.List(db, ds, key)
  local l = tbl(db, ds, key)
  return l and l.list or {}
end

function Log.Keys(db, ds)
  local keys = {}
  for k in pairs((db.log or {})[ds] or {}) do keys[#keys + 1] = k end
  table.sort(keys)
  return keys
end

-- Ny post för den inloggade karaktären. Får nästa löpnummer och tiden nu.
function Log.Append(db, ds, key, entry, now)
  local l = tbl(db, ds, key, true)
  local last = l.list[#l.list]
  -- l.base: högsta löpnumret som funnits, om listan tömts (Forget.lua): numren börjar aldrig om
  entry.s = math.max(last and last.s or 0, tonumber(l.base) or 0) + 1
  entry.t = entry.t or math.floor(now)
  l.list[#l.list + 1] = entry
  return entry
end

-- Plats i listan för löpnummer s: index för första posten med post.s >= s.
local function lowerBound(list, s)
  local lo, hi = 1, #list
  while lo <= hi do
    local mid = math.floor((lo + hi) / 2)
    if list[mid].s < s then lo = mid + 1 else hi = mid - 1 end
  end
  return lo
end

-- En post från ett annat konto. Returnerar true om den var ny. now + def.keep: för gamla poster tas inte emot.
function Log.Insert(db, ds, key, entry, now)
  local def = Store.datasets[ds]
  local s = type(entry) == "table" and tonumber(entry.s)
  if not def or def.kind ~= "log" or not s or s < 1 or s ~= math.floor(s) or not tonumber(entry.t) then return false end
  if def.keep and now and entry.t < now - def.keep then return false end
  if Store.Forgotten(db, key, entry.t) then return false end
  local list = tbl(db, ds, key, true).list
  local last = list[#list]
  if not last or last.s < s then list[#list + 1] = entry; return true end
  local i = lowerBound(list, s)
  if list[i] and list[i].s == s then return false end
  table.insert(list, i, entry)
  return true
end

-- Intervallen av löpnummer som finns: { { lo, hi }, ... }
function Log.Ranges(list)
  local out = {}
  local cur
  for _, e in ipairs(list) do
    if cur and e.s == cur[2] + 1 then
      cur[2] = e.s
    else
      cur = { e.s, e.s }
      out[#out + 1] = cur
    end
  end
  return out
end

function Log.RangesText(ranges)
  local t = {}
  for i, r in ipairs(ranges) do t[i] = r[1] == r[2] and tostring(r[1]) or (r[1] .. "-" .. r[2]) end
  return table.concat(t, ",")
end

function Log.ParseRanges(text)
  local out = {}
  for part in tostring(text or ""):gmatch("[^,]+") do
    local lo, hi = part:match("^(%d+)%-(%d+)$")
    if not lo then lo = part:match("^(%d+)$"); hi = lo end
    if lo then out[#out + 1] = { tonumber(lo), tonumber(hi) } end
  end
  return out
end

local function inRanges(ranges, s)
  for _, r in ipairs(ranges) do
    if s >= r[1] and s <= r[2] then return true end
  end
  return false
end

function Log.Line(ds, key, entry)
  return table.concat({ "L", ds, Store.Esc(key), Store.Num(entry.s), Store.Num(entry.t), Store.Encode(Store.datasets[ds], entry) }, ";")
end

function Log.Parse(line)
  local f = Store.Split(line, ";", 6)
  local def = Store.datasets[f[2] or ""]
  local s, t = tonumber(f[4]), tonumber(f[5])
  if f[1] ~= "L" or not def or def.kind ~= "log" or not f[3] or f[3] == "" or not s or not t then return nil end
  local entry = Store.Decode(def, f[6])
  if type(entry) ~= "table" then return nil end
  entry.s, entry.t = s, t
  return f[2], Store.Unesc(f[3]), entry
end

-- Poster yngre än gränsen (def.keep); utan gräns allt. Gränsen flyttas ett dygn i taget, så två konton som
-- räknar med några sekunders mellanrum får samma gräns.
local function horizon(def, now)
  if not (def.keep and now) then return nil end
  return math.floor((now - def.keep) / 86400) * 86400
end

-- Sammanfattning av ett dataset: "L;ds;key=intervall" per rad, sorterat. Poster äldre än gränsen räknas inte, så
-- två konton som rensat vid olika tillfällen ändå beskriver samma sak.
function Log.Digest(db, ds, now)
  local def = Store.datasets[ds]
  local from = horizon(def, now)
  local lines = {}
  for _, key in ipairs(Log.Keys(db, ds)) do
    local list = db.log[ds][key].list or {}
    if from then
      local kept = {}
      for _, e in ipairs(list) do if e.t >= from then kept[#kept + 1] = e end end
      list = kept
    end
    if #list > 0 then lines[#lines + 1] = ("L;%s;%s=%s"):format(ds, Store.Esc(key), Log.RangesText(Log.Ranges(list))) end
  end
  return lines
end

-- Poster som finns här men inte hos motparten (have = { [key] = intervall }): { { t, line }, ... } osorterat.
function Log.Missing(db, ds, have, now, into)
  local def = Store.datasets[ds]
  local from = horizon(def, now)
  into = into or {}
  for _, key in ipairs(Log.Keys(db, ds)) do
    local theirs = have[key] or {}
    for _, e in ipairs(db.log[ds][key].list or {}) do
      if (not from or e.t >= from) and not inRanges(theirs, e.s) then
        into[#into + 1] = { e.t, Log.Line(ds, key, e) }
      end
    end
  end
  return into
end

-- Tar bort poster äldre än def.keep. Returnerar antalet.
function Log.Prune(db, ds, now)
  local def = Store.datasets[ds]
  local from = def and horizon(def, now)
  if not from then return 0 end
  local n = 0
  for _, key in ipairs(Log.Keys(db, ds)) do
    local l = db.log[ds][key]
    local kept = {}
    for _, e in ipairs(l.list or {}) do
      if e.t >= from then kept[#kept + 1] = e else n = n + 1 end
    end
    -- löpnumret får inte börja om: den sista posten blir kvar även om den är gammal
    if #kept == 0 and l.list and #l.list > 0 then kept[1] = l.list[#l.list]; n = n - 1 end
    l.list = kept
  end
  return n
end

function Log.Count(db, ds)
  local n = 0
  for _, key in ipairs(Log.Keys(db, ds)) do n = n + #(db.log[ds][key].list or {}) end
  return n
end
