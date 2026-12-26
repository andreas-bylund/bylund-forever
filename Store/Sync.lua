local ADDON, ns = ...
-- Sync: vad två konton behöver säga till varandra, som ren text (Comm.lua sköter själva meddelandena).
--
-- Tre steg, så att två konton med samma data bara byter ett litet meddelande:
--   1. Summary   "ds=kontrollsumma" per dataset. Den som får en jämför med sin egen (Sync.Differing).
--   2. Digest    för de dataset som skiljer: "@ds1,ds2" följt av "S;ds;key=t" / "L;ds;key=intervall".
--   3. Answer    den som får en digest skickar raderna motparten saknar: bilder först, sedan loggposter
--                nyast först (så det senaste är framme direkt och gammal historik fylls på efter hand).
-- Sync.Apply tar in sådana rader.
local Store, Snap, Log = ns.Store, ns.Snap, ns.Log
local Sync = {}
ns.Sync = Sync

local function digestLines(db, ds, now)
  local def = Store.datasets[ds]
  if def.kind == "snap" then return Snap.Digest(db, ds) end
  return Log.Digest(db, ds, now)
end

-- Ett dataset med def.quiet nämns bara när det har något (ett per yrke: de flesta är tomma på de flesta konton).
local EMPTY = Store.Hash("")
function Sync.Summary(db, now)
  local lines = {}
  for _, ds in ipairs(Store.order) do
    local d = digestLines(db, ds, now)
    if #d > 0 or not Store.datasets[ds].quiet then lines[#lines + 1] = ds .. "=" .. Store.Hash(table.concat(d, "\n")) end
  end
  return table.concat(lines, "\n")
end

-- Dataset (som finns här) där motpartens kontrollsumma saknas eller skiljer. Ett tomt quiet-dataset saknas med flit.
function Sync.Differing(db, summary, now)
  local theirs = {}
  for line in tostring(summary or ""):gmatch("[^\n]+") do
    local ds, h = line:match("^([^=]+)=(%x+)$")
    if ds then theirs[ds] = h end
  end
  local out = {}
  for _, ds in ipairs(Store.order) do
    if (theirs[ds] or Store.datasets[ds].quiet and EMPTY) ~= Store.Hash(table.concat(digestLines(db, ds, now), "\n")) then out[#out + 1] = ds end
  end
  return out
end

function Sync.Digest(db, list, now)
  local lines = { "@" .. table.concat(list, ",") }
  for _, ds in ipairs(list) do
    if Store.datasets[ds] then
      for _, l in ipairs(digestLines(db, ds, now)) do lines[#lines + 1] = l end
    end
  end
  return table.concat(lines, "\n")
end

-- Raderna motparten saknar, givet dess digest. opts.skipKey = motpartens egen karaktär (dess bilder skickas inte).
function Sync.Answer(db, digest, now, opts)
  local covered, snapHave, logHave = {}, {}, {}
  for line in tostring(digest or ""):gmatch("[^\n]+") do
    if line:sub(1, 1) == "@" then
      for ds in line:sub(2):gmatch("[^,]+") do covered[#covered + 1] = ds end
    else
      local kind, ds, key, value = line:match("^([SL]);([^;]+);([^=]+)=(.*)$")
      if kind == "S" then
        snapHave[ds] = snapHave[ds] or {}
        snapHave[ds][Store.Unesc(key)] = tonumber(value)
      elseif kind == "L" then
        logHave[ds] = logHave[ds] or {}
        logHave[ds][Store.Unesc(key)] = Log.ParseRanges(value)
      end
    end
  end
  local out, logs = {}, {}
  for _, ds in ipairs(covered) do
    local def = Store.datasets[ds]
    if def and def.kind == "snap" then
      for _, l in ipairs(Snap.Newer(db, ds, snapHave[ds] or {}, opts and opts.skipKey)) do out[#out + 1] = l end
    elseif def then
      Log.Missing(db, ds, logHave[ds] or {}, now, logs)
    end
  end
  table.sort(logs, function(a, b)
    if a[1] ~= b[1] then return a[1] > b[1] end
    return a[2] < b[2]
  end)
  for _, e in ipairs(logs) do out[#out + 1] = e[2] end
  return out
end

-- Tar in rader. Returnerar antal ändrade bilder, antal nya loggposter och antal trasiga rader.
-- opts.skipKey: bilder för den nyckeln hoppas över (den inloggade karaktären är alltid färskast själv).
-- opts.onSnap(ds, key, rec) / opts.onLog(ds, key, entry) anropas för det som togs in.
function Sync.Apply(db, text, now, opts)
  local snaps, logs, bad = 0, 0, 0
  for line in tostring(text or ""):gmatch("[^\n]+") do
    local kind = line:sub(1, 2)
    if kind == "S;" then
      local ds, key, rec = Snap.Parse(line)
      if not ds then
        bad = bad + 1
      elseif not (opts and opts.skipKey == key) and Snap.Merge(db, ds, key, rec) then
        snaps = snaps + 1
        if opts and opts.onSnap then opts.onSnap(ds, key, rec) end
      end
    elseif kind == "L;" then
      local ds, key, entry = Log.Parse(line)
      if not ds then
        bad = bad + 1
      elseif Log.Insert(db, ds, key, entry, now) then
        logs = logs + 1
        if opts and opts.onLog then opts.onLog(ds, key, entry) end
      end
    else
      bad = bad + 1
    end
  end
  return snaps, logs, bad
end

-- Packar rader i buntar om högst `size` byte (hela rader), så ett tappat meddelande bara kostar en bunt.
function Sync.Bundles(lines, size)
  local out, cur, len = {}, {}, 0
  for _, l in ipairs(lines) do
    if #cur > 0 and len + #l + 1 > size then
      out[#out + 1] = table.concat(cur, "\n")
      cur, len = {}, 0
    end
    cur[#cur + 1] = l
    len = len + #l + 1
  end
  if #cur > 0 then out[#out + 1] = table.concat(cur, "\n") end
  return out
end
