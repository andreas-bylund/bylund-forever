local ADDON, ns = ...
-- ItemHistory: priser och värde över tid för det du äger.
--   dataset "itemhist"  logg, 400 dagar, en punkt = { p = "itemID.pris/itemID.pris/...", v = "konto.koppar/..." }
--   p: styckpris (Auctionator) för de 200 föremål som är värda mest hos dig, men BARA de priser som ändrats sedan
--      förra punkten (ett föremål som saknas i en punkt behåller sitt senaste pris). Handlarpriser sparas inte:
--      de ändras aldrig.
--   v: värdet av varje kontos föremål (alla föremål, även de med handlarpris), räknat med det skrivande kontots priser.
-- Auctionator ger bara dagens pris, så historiken börjar den dag addonen installeras. En punkt skrivs när något
-- pris har ändrats (högst en per timme), eller en gång per dygn. Bara ett konto som har skannat AH i dag skriver
-- (lägsta prisålder 0 dagar). Punkterna skrivs under den inloggade karaktärens nyckel men gäller alla: läsningen
-- slår ihop alla nycklar i tidsordning.
-- Storlek: första punkten är ca 3 kB (200 priser), sedan bara ändringarna.
local Store, Snap, Log = ns.Store, ns.Snap, ns.Log
local IH = {}
ns.ItemHistory = IH

IH.DS = "itemhist"
IH.LIMIT = 200
IH.MIN_GAP = 3600
IH.HEARTBEAT = 86400
IH.PERIODS = { { key = "7d", seconds = 7 * 86400 }, { key = "30d", seconds = 30 * 86400 },
  { key = "90d", seconds = 90 * 86400 }, { key = "all" } }

Store.Register({ name = IH.DS, kind = "log", keep = 400 * 86400, fields = { { "p", "s" }, { "v", "s" } } })

-- ---------------------------------------------------------------- text
-- { [nyckel] = heltal } <-> "nyckel.tal/nyckel.tal", sorterat på nyckel
function IH.Pack(map)
  local keys = {}
  for k in pairs(map) do keys[#keys + 1] = k end
  table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
  local out = {}
  for i, k in ipairs(keys) do out[i] = ("%s.%d"):format(tostring(k), map[k]) end
  return table.concat(out, "/")
end

function IH.Unpack(text, numericKeys)
  local map = {}
  for k, v in tostring(text or ""):gmatch("([^./]+)%.(%d+)") do
    local key = k
    if numericKeys then key = tonumber(k) end
    if key then map[key] = tonumber(v) end
  end
  return map
end

-- ---------------------------------------------------------------- dagens läge
-- Konton som har någon karaktär med inventering.
function IH.Accounts(db)
  local seen, out = {}, {}
  for _, loc in ipairs(ns.Inventory.LOCS) do
    for key in pairs(Snap.All(db, "inv_" .. loc)) do
      local ch = Snap.Get(db, "char", key)
      local id = ch and ch.account
      if id and id ~= "" and not seen[id] and not tostring(id):find("[./]") then
        seen[id] = true
        out[#out + 1] = id
      end
    end
  end
  table.sort(out)
  return out
end

-- { prices = { [itemID] = styckpris } för de LIMIT mest värda föremålen med AH-pris,
--   values = { [konto] = koppar }, minAge = lägsta prisålder i dagar (nil = okänd) }
function IH.Snapshot(db)
  local s = { prices = {}, values = {}, minAge = nil }
  local rows = {}
  for _, r in ipairs(ns.Inventory.Rows(db, {})) do
    if r.source == "ah" and r.value > 0 then rows[#rows + 1] = r end
  end
  table.sort(rows, function(a, b) if a.value ~= b.value then return a.value > b.value end return a.item < b.item end)
  for i = 1, math.min(IH.LIMIT, #rows) do
    local r = rows[i]
    s.prices[r.item] = math.floor(r.unit)
    local age = ns.Prices.Age(r.item)
    if age and (not s.minAge or age < s.minAge) then s.minAge = age end
  end
  for _, id in ipairs(IH.Accounts(db)) do
    local v = ns.Inventory.Value(db, { account = id })
    if v > 0 then s.values[id] = math.floor(v) end
  end
  return s
end

-- ---------------------------------------------------------------- läsa
-- Alla punkter från alla nycklar i tidsordning: { { t, p = { [itemID] = pris }, v = { [konto] = koppar } }, ... }.
-- Sparas tills antalet poster ändras (fliken ritas om ofta).
local cache = {}
function IH.Timeline(db)
  local count = 0
  local keys = Log.Keys(db, IH.DS)
  for _, key in ipairs(keys) do count = count + #Log.List(db, IH.DS, key) end
  if cache.db == db and cache.count == count then return cache.list end
  local out = {}
  for _, key in ipairs(keys) do
    for _, e in ipairs(Log.List(db, IH.DS, key)) do
      out[#out + 1] = { t = e.t, p = IH.Unpack(e.p, true), v = IH.Unpack(e.v) }
    end
  end
  table.sort(out, function(a, b) return a.t < b.t end)
  cache = { db = db, count = count, list = out }
  return out
end

-- Senast kända pris per föremål, och tiden för den senaste punkten.
function IH.State(timeline)
  local prices, last = {}, nil
  for _, pt in ipairs(timeline) do
    for id, v in pairs(pt.p) do prices[id] = v end
    last = pt.t
  end
  return prices, last
end

function IH.PeriodStart(db, period, now)
  for _, p in ipairs(IH.PERIODS) do
    if p.key == period and p.seconds then return now - p.seconds end
  end
  local first = IH.Timeline(db)[1]
  return math.min(first and first.t or now, now - 86400)
end

-- Serie { { t, v }, ... } mellan from och now: värdet som gällde vid from först, det senaste draget fram till now.
-- step(punkt) uppdaterar läget och ger värdet (nil = inget att rita än).
local function series(timeline, from, now, step)
  local out, before = {}, nil
  for _, pt in ipairs(timeline) do
    if pt.t > now then break end
    local v = step(pt)
    if v ~= nil then
      if pt.t < from then before = v else out[#out + 1] = { pt.t, v } end
    end
  end
  if before ~= nil then table.insert(out, 1, { from, before }) end
  local last = out[#out]
  if last and last[1] < now then out[#out + 1] = { now, last[2] } end
  return out
end

-- Ett föremåls styckpris över tid.
function IH.PriceSeries(db, itemID, from, now)
  local price
  return series(IH.Timeline(db), from, now, function(pt)
    if pt.p[itemID] then price = pt.p[itemID] end
    return price
  end)
end

-- Värdet av föremålen över tid: ett konto, eller summan av alla (account = nil).
function IH.ValueSeries(db, account, from, now)
  local state = {}
  return series(IH.Timeline(db), from, now, function(pt)
    for id, v in pairs(pt.v) do state[id] = v end
    if account then return state[account] end
    local sum, any = 0, false
    for _, v in pairs(state) do sum, any = sum + v, true end
    return any and sum or nil
  end)
end

-- ---------------------------------------------------------------- spara
-- Skriver en punkt om det finns något nytt. Returnerar posten, eller nil och skälet.
function IH.Record(db, key, snap, now)
  if next(snap.prices) == nil then return nil, "no prices" end
  if snap.minAge and snap.minAge >= 1 then return nil, "stale" end
  local state, last = IH.State(IH.Timeline(db))
  if last and now - last < IH.MIN_GAP then return nil, "recent" end
  local delta = {}
  for id, v in pairs(snap.prices) do
    if state[id] ~= v then delta[id] = v end
  end
  if next(delta) == nil and last and now - last < IH.HEARTBEAT then return nil, "same" end
  return Log.Append(db, IH.DS, key, { p = IH.Pack(delta), v = IH.Pack(snap.values) }, now)
end

function IH.Check(reason)
  local db = ns.db
  if not db or not ns.Prices.HasAuctionator() then return nil, "no auctionator" end
  local entry, why = IH.Record(db, ns.PlayerKey(), IH.Snapshot(db), ns.Now())
  if not entry then return nil, why end
  if db.settings.debug then ns.Print(("item history (%s): saved %d bytes"):format(tostring(reason), #entry.p + #entry.v)) end
  if ns.Comm then ns.Comm.Push(Log.Line(IH.DS, ns.PlayerKey(), entry)) end
  ns:Fire("DataChanged")
  return entry
end

-- ---------------------------------------------------------------- händelser
local f = CreateFrame("Frame")
ns.W.RegisterEvents(f, { "AUCTION_HOUSE_CLOSED" })
f:SetScript("OnEvent", function() ns.Debounce("ItemHistory", 3, function() IH.Check("ah") end) end)
ns:On("Login", function()
  if C_Timer and C_Timer.After then C_Timer.After(25, function() IH.Check("login") end) end
end)
local ticks = 0
ns:On("Tick", function()
  local db = ns.db
  if db and not IH.pruned then IH.pruned = true; Log.Prune(db, IH.DS, ns.Now()) end
  ticks = ticks + 1
  if ticks % 20 == 0 then IH.Check("tick") end   -- var 10:e minut
end)
