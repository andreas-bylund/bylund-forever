local ADDON, root = ...
local ns = root.CD
-- PriceLog: prishistorik för cooldown-recepten, så Cooldowns-fliken kan visa vinsten över tid.
--   dataset "cdprice"  logg, 400 dagar: { data = "spellID.sell.cost/spellID.sell.cost/..." } vid tiden t
--   sell = produktens pris × antal FÖRE AH:s avgift, cost = materialen. Avgiften dras när serien läses, så två
--   konton med olika inställning ändå sparar samma sak.
-- Auctionator ger bara dagens pris, så historiken börjar den dag addonen installeras. En punkt skrivs när
-- priserna har ändrats (högst en per timme), eller en gång per dygn om de står still. Bara ett konto som har
-- skannat AH i dag skriver (lägsta prisålder 0 dagar): ett konto med gamla priser skulle annars skriva tillbaka dem.
-- Varje konto har sin egen Auctionator-prislista, och de är sällan lika gamla. Före 0.13.1 räckte det att EN
-- vara var skannad i dag för att kontot skulle skriva alla sina priser, även veckogamla, och kontona skrev över
-- varandra fram och tillbaka (sågs 2026-12-21 som spikar i grafen: Bank-kontots gamla transmute-pris kom
-- tillbaka varje gång det loggade in). Två skydd:
--   skriva: ett recept tas bara med när alla dess priser är skannade i dag på det här kontot, och en punkt
--           skrivs bara när kontots EGNA priser har ändrats sedan det sist skrev.
--   läsa:   ett kontos värde för ett recept räknas bara när det har ändrats sedan kontot sist skrev det ("senaste
--           ändringen vinner"). Att ett konto upprepar sitt gamla värde säger inget nytt. Det första värdet från
--           ett konto räknas bara om inget annat konto har skrivit receptet före: det kan vara hur gammalt som helst.
--           Säljpris och material bedöms var för sig (0.13.2): annars räknades ett gammalt säljpris som nytt varje
--           gång kontots materialpris ändrades (Mooncloth 17-21 december 2026).
-- Punkterna skrivs under den inloggade karaktärens nyckel (loggar har en ägare per nyckel) men gäller alla:
-- läsningen slår ihop alla nycklar i tidsordning. Ett recept som saknas i en punkt behåller sitt senaste värde.
local Log, Prices = root.Log, ns.Prices
local PL = {}
ns.PriceLog = PL

PL.DS = "cdprice"
PL.MIN_GAP = 3600      -- kortaste tiden mellan två punkter
PL.HEARTBEAT = 86400   -- oförändrade priser: en punkt per dygn
PL.PERIODS = { { key = "7d", seconds = 7 * 86400 }, { key = "30d", seconds = 30 * 86400 },
  { key = "90d", seconds = 90 * 86400 }, { key = "all" } }

root.Store.Register({ name = PL.DS, kind = "log", keep = 400 * 86400, fields = { { "data", "s" } } })

-- ---------------------------------------------------------------- text
function PL.Pack(map)
  local ids = {}
  for id in pairs(map) do ids[#ids + 1] = id end
  table.sort(ids)
  local out = {}
  for i, id in ipairs(ids) do out[i] = ("%d.%d.%d"):format(id, map[id].sell, map[id].cost) end
  return table.concat(out, "/")
end

function PL.Unpack(text)
  local map = {}
  for id, sell, cost in tostring(text or ""):gmatch("(%d+)%.(%d+)%.(%d+)") do
    map[tonumber(id)] = { sell = tonumber(sell), cost = tonumber(cost) }
  end
  return map
end

-- ---------------------------------------------------------------- dagens priser
-- { [spellID] = { sell, cost } } för varje recept där alla priser finns, plus lägsta prisålder i dagar
-- (nil = Auctionator säger ingen ålder). Tom utan Auctionator.
function PL.Snapshot()
  local map, minAge = {}, nil
  if not Prices.Available() then return map, nil end
  local old   -- sätts när ett pris i receptet som räknas är äldre än i dag
  local function price(id)
    local p, age = Prices.Item(id)
    if p and age and (not minAge or age < minAge) then minAge = age end
    if p and age and age >= 1 then old = true end
    return p
  end
  for _, def in ipairs(ns.COOLDOWNS) do
    if def.essences then
      local sum, n = 0, 0
      old = false
      for _, id in ipairs(def.essences) do
        local p = price(id)
        if p then sum, n = sum + p, n + 1 end
      end
      if n == #def.essences and n > 0 and not old then
        map[def.spells[1][1]] = { sell = math.floor(sum / n * (def.essenceCount or 3)), cost = 0 }
      end
    else
      for _, s in ipairs(def.spells) do
        if s[4] then
          old = false
          local p = price(s[4])
          local cost, ok = 0, p ~= nil
          local reag = s[6] or {}
          for i = 1, #reag - 1, 2 do
            local rp = price(reag[i])
            if rp then cost = cost + rp * reag[i + 1] else ok = false end
          end
          if ok and not old then map[s[1]] = { sell = math.floor(p * (s[5] or 1)), cost = math.floor(cost) } end
        end
      end
    end
  end
  return map, minAge
end

-- ---------------------------------------------------------------- läsa
-- Kontot bakom en nyckel (karaktären som skrev punkten). Okänd karaktär räknas som ett eget konto.
function PL.AccountOf(db, key)
  local ch = root.Snap and root.Snap.Get(db, "char", key)
  return (ch and ch.account) or ("?" .. tostring(key))
end

-- Alla punkter som de skrevs, i tidsordning: { { t = , map = , key = , account = }, ... }
function PL.Raw(db)
  local out = {}
  for _, key in ipairs(Log.Keys(db, PL.DS)) do
    local account = PL.AccountOf(db, key)
    for _, e in ipairs(Log.List(db, PL.DS, key)) do
      out[#out + 1] = { t = e.t, map = PL.Unpack(e.data), key = key, account = account }
    end
  end
  table.sort(out, function(a, b)
    if a.t ~= b.t then return a.t < b.t end
    return a.key < b.key
  end)
  return out
end

-- Det varje konto sist skrev: { [account] = { t = , map = { [spellID] = { sell, cost } } } }
function PL.Own(raw)
  local own = {}
  for _, p in ipairs(raw) do
    local o = own[p.account] or { map = {} }
    own[p.account] = o
    for id, v in pairs(p.map) do o.map[id] = v end
    o.t = p.t
  end
  return own
end

-- Punkterna som räknas, i tidsordning: { { t = , map = }, ... }. Bara värden som är en ändring för kontot som
-- skrev dem är kvar (se överst); punkter utan något kvar faller bort.
function PL.Timeline(db)
  local out, own, current = {}, {}, {}   -- current: det gällande värdet per recept
  for _, p in ipairs(PL.Raw(db)) do
    local mine = own[p.account] or {}
    own[p.account] = mine
    local keep
    for id, v in pairs(p.map) do
      local before, cur = mine[id], current[id]
      local new
      if not cur then
        new = { sell = v.sell, cost = v.cost }
      elseif before and (before.sell ~= v.sell or before.cost ~= v.cost) then
        new = { sell = before.sell ~= v.sell and v.sell or cur.sell, cost = before.cost ~= v.cost and v.cost or cur.cost }
      end
      if new then
        keep = keep or {}
        keep[id], current[id] = new, new
      end
      mine[id] = v
    end
    if keep then out[#out + 1] = { t = p.t, map = keep } end
  end
  return out
end

-- Det senast kända värdet för varje recept, och tiden för den senaste punkten.
function PL.State(timeline)
  local state, last = {}, nil
  for _, p in ipairs(timeline) do
    for id, v in pairs(p.map) do state[id] = v end
    last = p.t
  end
  return state, last
end

local function cutOf(db)
  if Prices.Cut then return Prices.Cut() end
  return 1
end

function PL.Profit(v, cut)
  return math.floor(v.sell * (cut or 1)) - v.cost
end

function PL.PeriodStart(db, period, now)
  for _, p in ipairs(PL.PERIODS) do
    if p.key == period and p.seconds then return now - p.seconds end
  end
  local first = PL.Timeline(db)[1]
  return math.min(first and first.t or now, now - 86400)
end

-- Går igenom tidslinjen och kallar value(state) vid varje punkt: en serie { { t, v }, ... } mellan from och now.
-- Värdet som gällde vid from blir första punkten, och det senaste värdet dras fram till now.
local function series(timeline, from, now, value)
  local out, state, before = {}, {}, nil
  for _, p in ipairs(timeline) do
    if p.t > now then break end
    for id, v in pairs(p.map) do state[id] = v end
    local v = value(state)
    if v ~= nil then
      if p.t < from then before = v else out[#out + 1] = { p.t, v } end
    end
  end
  if before ~= nil then table.insert(out, 1, { from, before }) end
  local last = out[#out]
  if last and last[1] < now then out[#out + 1] = { now, last[2] } end
  return out
end

-- Ett recept: tre serier (vinst, produktens pris efter avgift, materialkostnad).
function PL.RecipeSeries(db, spellID, from, now)
  local tl, cut = PL.Timeline(db), cutOf(db)
  local function pick(fn)
    return series(tl, from, now, function(state)
      local v = state[spellID]
      return v and fn(v) or nil
    end)
  end
  return {
    profit = pick(function(v) return PL.Profit(v, cut) end),
    sell = pick(function(v) return math.floor(v.sell * cut) end),
    cost = pick(function(v) return v.cost end),
  }
end

-- Guld per dag för en uppsättning cooldowns över tid. groups = { { { spellID, sekunder }, ... }, ... }: en grupp
-- per karaktär och cooldown med recepten den kan; vid varje punkt räknas gruppens bästa recept (bara vinst).
function PL.TotalSeries(db, groups, from, now)
  local cut = cutOf(db)
  return series(PL.Timeline(db), from, now, function(state)
    local sum, any = 0, false
    for _, g in ipairs(groups) do
      local best
      for _, r in ipairs(g) do
        local v = state[r[1]]
        if v then
          any = true
          local perDay = Prices.PerDay(PL.Profit(v, cut), r[2])
          if perDay > 0 and (not best or perDay > best) then best = perDay end
        end
      end
      sum = sum + (best or 0)
    end
    return any and sum or nil
  end)
end

-- ---------------------------------------------------------------- spara
-- Skriver en punkt om det finns något nytt att säga. Returnerar posten, eller nil och skälet.
function PL.Record(db, key, map, minAge, now)
  if next(map) == nil then return nil, "no prices" end
  if minAge and minAge >= 1 then return nil, "stale" end
  -- jämförs med det här kontots egna senaste punkt, inte med vad andra konton har skrivit sedan dess
  local own = PL.Own(PL.Raw(db))[PL.AccountOf(db, key)] or { map = {} }
  local state, last = own.map, own.t
  if last and now - last < PL.MIN_GAP then return nil, "recent" end
  local changed = false
  for id, v in pairs(map) do
    local old = state[id]
    if not old or old.sell ~= v.sell or old.cost ~= v.cost then changed = true; break end
  end
  if not changed and last and now - last < PL.HEARTBEAT then return nil, "same" end
  return Log.Append(db, PL.DS, key, { data = PL.Pack(map) }, now)
end

function PL.Check(reason)
  local db = root.db
  if not db then return nil end
  local map, minAge = PL.Snapshot()
  local entry, why = PL.Record(db, root.PlayerKey(), map, minAge, root.Now())
  if not entry then return nil, why end
  if db.settings.debug then root.Print("price log (" .. tostring(reason) .. "): saved " .. entry.data) end
  if root.Comm then root.Comm.Push(Log.Line(PL.DS, root.PlayerKey(), entry)) end
  root:Fire("DataChanged")
  return entry
end

-- ---------------------------------------------------------------- händelser
root:On("Login", function()
  if C_Timer and C_Timer.After then C_Timer.After(20, function() PL.Check("login") end) end
end)
local ticks = 0
root:On("Tick", function()
  local db = root.db
  if db and not PL.pruned then PL.pruned = true; Log.Prune(db, PL.DS, root.Now()) end
  ticks = ticks + 1
  if ticks % 20 == 0 then PL.Check("tick") end   -- var 10:e minut
end)
