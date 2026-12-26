local ADDON, ns = ...
-- Gold: guld per karaktär, nu och över tid.
--   dataset "gold"     ögonblicksbild: { copper }
--   dataset "goldlog"  logg: { copper } vid tiden t. Högst en punkt per 10 minuter och karaktär, sparas 400 dagar.
-- När en ny punkt skrivs efter en paus läggs också värdet som gällde fram till ändringen in (med sin egen tid), så
-- kurvan inte lutar över en lång period där guldet stod still.
-- GetMoney() kan svara 0 medan karaktären laddas in eller ut: en nolla sparas bara om den kommer från en
-- PLAYER_MONEY-händelse minst 10 s efter inloggningen. Inget läses vid PLAYER_LOGOUT.
-- Serier för grafen (Gold.Series) är summan över de valda karaktärerna. En karaktär räknas med sitt första kända
-- värde även före sin första punkt, annars skulle totalen hoppa upp varje gång en ny karaktär loggas in första gången.
local Store, Snap, Log = ns.Store, ns.Snap, ns.Log
local Gold = {}
ns.Gold = Gold
Gold.STEP = 600
Gold.KEEP = 400 * 86400
Gold.PERIODS = { { key = "1d", seconds = 86400 }, { key = "7d", seconds = 7 * 86400 }, { key = "30d", seconds = 30 * 86400 },
  { key = "90d", seconds = 90 * 86400 }, { key = "1y", seconds = 365 * 86400 }, { key = "all" } }

Store.Register({ name = "gold", kind = "snap", fields = { { "copper", "n" } } })
Store.Register({ name = "goldlog", kind = "log", keep = Gold.KEEP, fields = { { "copper", "n" } } })

-- ---------------------------------------------------------------- spara
-- Nytt värde för en karaktär. Returnerar true om något ändrades, plus raderna att skicka till de andra kontona.
function Gold.Record(db, key, copper, now)
  copper = math.floor(tonumber(copper) or 0)
  local old = Snap.Get(db, "gold", key)
  if old and old.copper == copper then return false, {} end
  local lines = {}
  local list = Log.List(db, "goldlog", key)
  local last = list[#list]
  if not last or now - last.t >= Gold.STEP then
    if old and last and old.copper ~= last.copper and old.t > last.t then
      lines[#lines + 1] = Log.Line("goldlog", key, Log.Append(db, "goldlog", key, { copper = old.copper, t = old.t }, now))
    end
    lines[#lines + 1] = Log.Line("goldlog", key, Log.Append(db, "goldlog", key, { copper = copper }, now))
  end
  lines[#lines + 1] = Snap.Line("gold", key, Snap.Put(db, "gold", key, { copper = copper }, now))
  return true, lines
end

local loginAt
local outbox = {}
function Gold.Scan(reason)
  local db = ns.db
  if not db or type(GetMoney) ~= "function" then return false end
  local ok, copper = pcall(GetMoney)
  -- "secret values" i 12.x går inte att räkna med: prova
  if not ok or type(copper) ~= "number" or not pcall(function() return copper + 0 end) then return false end
  local now = ns.Now()
  if copper <= 0 and (reason ~= "money" or not loginAt or now - loginAt < 10) then return false end
  local changed, lines = Gold.Record(db, ns.PlayerKey(), copper, now)
  if not changed then return false end
  -- loot ger många små ändringar: de andra kontona får det senaste var 20:e sekund
  for _, line in ipairs(lines) do
    if line:sub(1, 1) == "S" then outbox.snap = line else outbox[#outbox + 1] = line end
  end
  ns.Debounce("GoldPush", 20, function()
    local out = outbox
    outbox = {}
    if not ns.Comm then return end
    for _, line in ipairs(out) do ns.Comm.Push(line) end
    if out.snap then ns.Comm.Push(out.snap) end
  end)
  ns:Fire("DataChanged")
  return true
end

-- ---------------------------------------------------------------- läsa
-- scope = nil (alla), { account = id } eller { key = karaktär }. Returnerar sorterade nycklar som har guld.
function Gold.Keys(db, scope)
  local keys = {}
  for key in pairs(Snap.All(db, "gold")) do
    local ok = true
    if scope and scope.key then ok = key == scope.key
    elseif scope and scope.account then
      local ch = Snap.Get(db, "char", key)
      ok = ch ~= nil and ch.account == scope.account
    end
    if ok then keys[#keys + 1] = key end
  end
  table.sort(keys)
  return keys
end

function Gold.Of(db, key)
  local rec = Snap.Get(db, "gold", key)
  return rec and rec.copper or nil
end

function Gold.Total(db, scope)
  local sum, keys = 0, Gold.Keys(db, scope)
  for _, key in ipairs(keys) do sum = sum + (Gold.Of(db, key) or 0) end
  return sum, #keys
end

-- En karaktärs punkter i tidsordning: loggen plus bilden som sista punkt.
function Gold.CharPoints(db, key)
  local out = {}
  for _, e in ipairs(Log.List(db, "goldlog", key)) do out[#out + 1] = { e.t, e.copper or 0 } end
  table.sort(out, function(a, b) return a[1] < b[1] end)   -- intagna poster kan ha kommit i annan ordning
  local snap = Snap.Get(db, "gold", key)
  local last = out[#out]
  if snap and (not last or snap.t > last[1]) then out[#out + 1] = { snap.t, snap.copper or 0 } end
  return out
end

-- Värdet vid tiden t: senaste punkten före t, eller den första om t är före alla.
local function valueAt(points, t, start)
  local i = start or 1
  while points[i + 1] and points[i + 1][1] <= t do i = i + 1 end
  return points[i][2], i
end

function Gold.PeriodStart(db, scope, period, now)
  for _, p in ipairs(Gold.PERIODS) do
    if p.key == period and p.seconds then return now - p.seconds end
  end
  local first = now - 86400
  for _, key in ipairs(Gold.Keys(db, scope)) do
    local l = Log.List(db, "goldlog", key)[1]
    local snap = Snap.Get(db, "gold", key)
    local t = math.min(l and l.t or now, snap and snap.t or now)
    if t < first then first = t end
  end
  return first
end

-- Summan över tid: { { t, copper }, ... } från from till to. Varje ändring blir en punkt; är de fler än maxPoints
-- (300) läses summan i stället av med jämna mellanrum.
function Gold.Series(db, scope, from, to, maxPoints)
  maxPoints = maxPoints or 300
  local chars, times, seen = {}, {}, {}
  local function add(t)
    if not seen[t] then seen[t] = true; times[#times + 1] = t end
  end
  for _, key in ipairs(Gold.Keys(db, scope)) do
    local pts = Gold.CharPoints(db, key)
    if #pts > 0 then
      chars[#chars + 1] = pts
      for _, p in ipairs(pts) do
        if p[1] > from and p[1] < to then add(p[1]) end
      end
    end
  end
  if #chars == 0 then return {} end
  if #times + 2 > maxPoints then
    times, seen = {}, {}
    for i = 1, maxPoints - 2 do add(from + (to - from) * i / (maxPoints - 1)) end
  end
  add(from); add(to)
  table.sort(times)
  local out, at = {}, {}
  for _, t in ipairs(times) do
    local sum = 0
    for c, pts in ipairs(chars) do
      local v
      v, at[c] = valueAt(pts, t, at[c])
      sum = sum + v
    end
    out[#out + 1] = { t, sum }
  end
  return out
end

-- Nyckeltal för en serie: { first, last, high, low, change, perDay }.
function Gold.Stats(points)
  if not points or #points == 0 then return nil end
  local s = { first = points[1][2], last = points[#points][2], high = points[1][2], low = points[1][2] }
  for _, p in ipairs(points) do
    if p[2] > s.high then s.high = p[2] end
    if p[2] < s.low then s.low = p[2] end
  end
  s.change = s.last - s.first
  s.perDay = s.change / math.max(1, (points[#points][1] - points[1][1]) / 86400)
  return s
end

-- Förändringen för en karaktär under de senaste `seconds` sekunderna (nil utan guld).
function Gold.Change(db, key, seconds, now)
  local pts = Gold.CharPoints(db, key)
  if #pts == 0 then return nil end
  return pts[#pts][2] - (valueAt(pts, now - seconds))
end

-- ---------------------------------------------------------------- händelser
local f = CreateFrame("Frame")
Gold.failedEvents = ns.W.RegisterEvents(f, { "PLAYER_MONEY" })
f:SetScript("OnEvent", function() ns.Debounce("GoldScan", 1, function() Gold.Scan("money") end) end)
ns:On("Login", function()
  loginAt = ns.Now()
  if C_Timer and C_Timer.After then C_Timer.After(3, function() Gold.Scan("login") end) end
end)
ns:On("Tick", function()
  Gold.Scan("tick")
  local db = ns.db
  if db and not Gold.pruned then Gold.pruned = true; Log.Prune(db, "goldlog", ns.Now()) end
end)
ns:On("Reset", function() Gold.Scan("manual") end)
