local ADDON, ns = ...
-- Lockouts: vilka raider (och andra instanser) varje karaktär är låst till, och när låset släpper.
--   dataset "lock" (bild): { list = { { name, diff, id, exp = servertid när låset släpper, kills, total, raid }, ... } }
-- Spelet svarar på RequestRaidInfo med UPDATE_INSTANCE_INFO; först då läses listan (före svaret är den tom, och en tom
-- läsning skulle ta bort riktiga lås). En karaktär utan lås får en tom lista: då vet vi att den är läst och fri.
-- Dungeons har inget lås i Forever, så det som syns är raider. Ett lås som gått ut räknas bort vid visning, så en
-- karaktär som inte varit inloggad sedan nollställningen står ändå som fri.
local Store, Snap = ns.Store, ns.Snap
local Lockouts = {}
ns.Lockouts = Lockouts
Lockouts.SLACK = 600       -- tiden kvar räknas om vid varje läsning: så stor skillnad är samma lås

-- ---------------------------------------------------------------- lagring:  "id:exp:kills:total:raid:namn:svårighet,..."
local function encode(rec)
  local parts = {}
  for i, l in ipairs(rec.list or {}) do
    parts[i] = table.concat({ Store.Num(l.id), Store.Num(l.exp), Store.Num(l.kills), Store.Num(l.total), l.raid and "1" or "0",
      Store.Esc(l.name), Store.Esc(l.diff or "") }, ":")
  end
  return table.concat(parts, ",")
end
local function decode(payload)
  local list = {}
  for part in payload:gmatch("[^,]+") do
    local f = Store.Split(part, ":")
    local exp, name = tonumber(f[2]), Store.Unesc(f[6])
    if exp and name ~= "" then
      list[#list + 1] = { id = tonumber(f[1]), exp = exp, kills = tonumber(f[3]), total = tonumber(f[4]), raid = f[5] == "1",
        name = name, diff = f[7] and f[7] ~= "" and Store.Unesc(f[7]) or nil }
    end
  end
  return { list = list }
end
Store.Register({ name = "lock", kind = "snap", encode = encode, decode = decode })
Lockouts.Encode, Lockouts.Decode = encode, decode

local function same(a, b)
  if not a or not a.list or #a.list ~= #b.list then return false end
  for i, l in ipairs(a.list) do
    local o = b.list[i]
    if l.name ~= o.name or l.diff ~= o.diff or l.kills ~= o.kills or l.total ~= o.total or math.abs(l.exp - o.exp) > Lockouts.SLACK then return false end
  end
  return true
end

-- Sparar karaktärens lås om de skiljer sig från de förra. Returnerar true om något ändrades.
function Lockouts.Save(db, key, list, now)
  table.sort(list, function(a, b)
    if a.name ~= b.name then return a.name < b.name end
    return (a.diff or "") < (b.diff or "")
  end)
  local rec = { list = list }
  if same(Snap.Get(db, "lock", key), rec) then return false end
  Snap.Put(db, "lock", key, rec, now)
  return true
end

-- ---------------------------------------------------------------- läsa ur spelet
local function plain(v)
  if issecretvalue and issecretvalue(v) then return nil end
  return v
end

function Lockouts.Scan()
  local db = ns.db
  if not db or type(GetNumSavedInstances) ~= "function" or type(GetSavedInstanceInfo) ~= "function" then return end
  local ok, n = pcall(GetNumSavedInstances)
  n = ok and tonumber(plain(n)) or nil
  if not n then return end
  local now, list = ns.Now(), {}
  for i = 1, n do
    local r = { pcall(GetSavedInstanceInfo, i) }
    -- namn, lås-id, sekunder kvar, svårighet, låst, förlängd, -, raid, spelare, svårighetens namn, bossar, dödade, -, instans-id
    -- ett förlängt lås (extended) är inte "låst" enligt spelet men gäller ändå
    local name, left, locked = plain(r[2]), tonumber(plain(r[4])), plain(r[6]) == true or plain(r[7]) == true
    if r[1] and type(name) == "string" and name ~= "" and locked and left and left > 0 then
      local diff, total = plain(r[11]), tonumber(plain(r[12]))
      list[#list + 1] = { name = name, exp = math.floor(now + left), raid = plain(r[9]) == true, id = tonumber(plain(r[15])),
        diff = type(diff) == "string" and diff ~= "" and diff or nil,
        total = total and total > 0 and total or nil, kills = total and total > 0 and tonumber(plain(r[13])) or nil }
    end
  end
  if not Lockouts.Save(db, ns.PlayerKey(), list, now) then return false end
  if ns.Comm then ns.Comm.Push(Snap.Line("lock", ns.PlayerKey(), Snap.Get(db, "lock", ns.PlayerKey()))) end
  ns:Fire("DataChanged")
  return true
end

-- /bf raids: skriver spelets eget svar rad för rad, även sådant som addonet hoppar över (utgångna lås).
function Lockouts.Report()
  Lockouts.Request()
  local function show(v)
    if issecretvalue and issecretvalue(v) then return "secret" end
    return tostring(v)
  end
  local function report()
    local ok, n = pcall(GetNumSavedInstances)
    ns.Print(ns.L.RAIDS_HEAD:format(ns.PlayerKey(), show(ok and n or nil)))
    for i = 1, ok and tonumber(plain(n)) or 0 do
      local r = { pcall(GetSavedInstanceInfo, i) }
      ns.Print(ns.L.RAIDS_ROW:format(show(r[2]), show(r[11]), show(r[6]), show(r[7]), show(r[4]), show(r[13]), show(r[12])))
    end
    Lockouts.Scan()
  end
  if C_Timer and C_Timer.After then C_Timer.After(2, report) else report() end
end

function Lockouts.Request()
  if type(RequestRaidInfo) == "function" then pcall(RequestRaidInfo) end
end

-- ---------------------------------------------------------------- frågor
-- Karaktärens lås som gäller nu, snarast släppt först; nil = aldrig läst.
function Lockouts.Of(db, key, now)
  local rec = Snap.Get(db, "lock", key)
  if not rec then return nil end
  local out = {}
  for _, l in ipairs(rec.list or {}) do if l.exp > now then out[#out + 1] = l end end
  table.sort(out, function(a, b) if a.exp ~= b.exp then return a.exp < b.exp end return a.name < b.name end)
  return out
end

-- "8/10", eller nil när spelet inte sagt hur många bossar det finns.
function Lockouts.Progress(l)
  return l.total and ("%d/%d"):format(l.kills or 0, l.total) or nil
end

-- En rad per raid som någon är låst till: { name, diff, exp, saved = { { key, lock }, ... }, free = { key, ... } }, den som
-- flest är låsta till först. free = de på högsta nivån som är lästa och inte låsta. Andra värdet: { max = antal på högsta
-- nivån, read = antal av dem som är lästa, unread = { key, ... } }. Dolda karaktärer är inte med.
function Lockouts.Raids(db, now, maxLevel)
  local byId, rows, info = {}, {}, { max = 0, read = 0, unread = {} }
  local ready = {}
  for _, e in ipairs(Store.Chars(db)) do
    if not (db.hidden and db.hidden[e.key]) then
      local locks = Lockouts.Of(db, e.key, now)
      if (tonumber(e.char.level) or 0) >= (maxLevel or 60) then
        info.max = info.max + 1
        if locks then info.read = info.read + 1; ready[#ready + 1] = e.key else info.unread[#info.unread + 1] = e.key end
      end
      for _, l in ipairs(locks or {}) do
        local id = l.name .. "\001" .. (l.diff or "")
        local r = byId[id]
        if not r then
          r = { id = id, name = l.name, diff = l.diff, exp = l.exp, saved = {}, free = {}, has = {} }
          byId[id] = r
          rows[#rows + 1] = r
        end
        r.exp = math.min(r.exp, l.exp)
        r.saved[#r.saved + 1] = { key = e.key, lock = l }
        r.has[e.key] = true
      end
    end
  end
  for _, r in ipairs(rows) do
    for _, key in ipairs(ready) do if not r.has[key] then r.free[#r.free + 1] = key end end
    table.sort(r.free)
    table.sort(r.saved, function(a, b) return a.key < b.key end)
  end
  table.sort(rows, function(a, b)
    if #a.saved ~= #b.saved then return #a.saved > #b.saved end
    return a.id < b.id
  end)
  table.sort(info.unread)
  return rows, info
end

-- ---------------------------------------------------------------- händelser
local f = CreateFrame("Frame")
Lockouts.failedEvents = ns.W.RegisterEvents(f, { "UPDATE_INSTANCE_INFO", "BOSS_KILL", "ENCOUNTER_END", "RAID_INSTANCE_WELCOME" })
f:SetScript("OnEvent", function(self, event)
  if not ns.db then return end
  if event == "UPDATE_INSTANCE_INFO" then ns.Debounce("LockScan", 1, Lockouts.Scan)
  else ns.Debounce("LockAsk", 5, Lockouts.Request) end   -- en boss föll eller ett lås trädde i kraft: fråga om listan
end)
ns:On("Login", function()
  if C_Timer and C_Timer.After then C_Timer.After(6, Lockouts.Request) end
end)
ns:On("Reset", Lockouts.Request)
