local ADDON, ns = ...
-- Snap: ögonblicksbilder. db.snap[dataset][key] = { t = servertid då bilden togs, ...datasetets fält }.
-- Ihopslagning: nyast t vinner. Rad på tråden:  S;dataset;key;t;nyttolast
local Store = ns.Store
local Snap = {}
ns.Snap = Snap

local function tbl(db, ds, create)
  db.snap = db.snap or {}
  local t = db.snap[ds]
  if not t and create then t = {}; db.snap[ds] = t end
  return t
end

function Snap.Get(db, ds, key)
  local t = tbl(db, ds)
  return t and t[key] or nil
end

function Snap.All(db, ds) return tbl(db, ds) or {} end

-- Den inloggade karaktärens egen bild: skrivs alltid, med tiden nu.
function Snap.Put(db, ds, key, rec, now)
  rec.t = math.floor(now)
  tbl(db, ds, true)[key] = rec
  local def = Store.datasets[ds]
  if def and def.onMerge then def.onMerge(db, key, rec) end
  return rec
end

-- En bild från ett annat konto. Returnerar true om den var nyare och togs in.
function Snap.Merge(db, ds, key, rec)
  local def = Store.datasets[ds]
  if not def or def.kind ~= "snap" or type(rec) ~= "table" or not tonumber(rec.t) then return false end
  if ds ~= "forgot" and Store.Forgotten(db, key, rec.t) then return false end
  local t = tbl(db, ds, true)
  local old = t[key]
  if old and (tonumber(old.t) or 0) >= rec.t then return false end
  t[key] = rec
  if def.onMerge then def.onMerge(db, key, rec) end
  return true
end

function Snap.Delete(db, ds, key)
  local t = tbl(db, ds)
  if t then t[key] = nil end
end

function Snap.Line(ds, key, rec)
  return table.concat({ "S", ds, Store.Esc(key), Store.Num(tonumber(rec.t) or 0), Store.Encode(Store.datasets[ds], rec) }, ";")
end

-- Rad -> ds, key, rec (eller nil). Nyttolasten får innehålla ";".
function Snap.Parse(line)
  local f = Store.Split(line, ";", 5)
  local def = Store.datasets[f[2] or ""]
  local t = tonumber(f[4])
  if f[1] ~= "S" or not def or def.kind ~= "snap" or not f[3] or f[3] == "" or not t then return nil end
  local rec = Store.Decode(def, f[5])
  if type(rec) ~= "table" then return nil end
  rec.t = t
  return f[2], Store.Unesc(f[3]), rec
end

-- Sammanfattning av ett dataset: "S;ds;key=t" per rad, sorterat (så samma data ger samma text på alla konton).
function Snap.Digest(db, ds)
  local keys, lines = {}, {}
  for k in pairs(Snap.All(db, ds)) do keys[#keys + 1] = k end
  table.sort(keys)
  for i, k in ipairs(keys) do
    lines[i] = ("S;%s;%s=%s"):format(ds, Store.Esc(k), Store.Num(tonumber(db.snap[ds][k].t) or 0))
  end
  return lines
end

-- Rader för de bilder som är nyare här än hos motparten (have = { [key] = t }). skipKey: motpartens egen
-- karaktär, den vet den själv bäst.
function Snap.Newer(db, ds, have, skipKey)
  local keys, out = {}, {}
  for k in pairs(Snap.All(db, ds)) do keys[#keys + 1] = k end
  table.sort(keys)
  for _, k in ipairs(keys) do
    local rec = db.snap[ds][k]
    if k ~= skipKey and (tonumber(rec.t) or 0) > (have[k] or 0) then out[#out + 1] = Snap.Line(ds, k, rec) end
  end
  return out
end
