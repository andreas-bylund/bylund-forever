local ADDON, ns = ...
-- Leveling: hur lång tid varje level tog och hur mycket XP per timme det gav.
--   dataset "lvl" (logg, sparas för alltid): en post per avklarad level, skriven när karaktären går upp:
--     { level = leveln som klarades, secs = spelad tid på den, xp = XP den krävde, quest = XP från quests,
--       exact = 1 när tiden täcker hela leveln (0: addonen började räkna mitt i den) }   t = när den klarades
--   dataset "lvlnow" (bild): leveln som pågår: { level, xp, max, secs, quest, exact }
-- Tiden är spelad tid: den räknas medan karaktären är inloggad (även stillastående), och rättas mot spelets egen
-- siffra varje gång /played visas (TIME_PLAYED_MSG). Första gången en karaktär ses ber addonen själv om /played,
-- så leveln som pågår får rätt tid; det ger spelets två rader i chatten en gång.
-- XP per timme = XP / spelad tid. Karaktärer på högsta leveln räknas inte.
local Store, Snap, Log = ns.Store, ns.Snap, ns.Log
local Leveling = {}
ns.Leveling = Leveling
Leveling.GAP = 120        -- längre uppehåll än så mellan två avläsningar räknas inte som spelad tid
Leveling.PUSH = 300       -- bilden av leveln som pågår skickas till de andra kontona högst så ofta

Store.Register({ name = "lvl", kind = "log",
  fields = { { "level", "n" }, { "secs", "n" }, { "xp", "n" }, { "quest", "n" }, { "exact", "n" } } })
Store.Register({ name = "lvlnow", kind = "snap",
  fields = { { "level", "n" }, { "xp", "n" }, { "max", "n" }, { "secs", "n" }, { "quest", "n" }, { "exact", "n" } } })

-- ---------------------------------------------------------------- räkna
function Leveling.Rate(xp, secs)
  if not xp or not secs or secs < 60 or xp <= 0 then return nil end
  return math.floor(xp / secs * 3600 + 0.5)
end

-- Raderna för en karaktär, lägsta leveln först: avklarade levels och sist den som pågår (current = true).
-- { level, secs, xp, quest, exact, t, rate, current, max }
function Leveling.Levels(db, key)
  local out, seen = {}, {}
  for _, e in ipairs(Log.List(db, "lvl", key)) do
    if e.level and not seen[e.level] then
      seen[e.level] = true
      out[#out + 1] = { id = e.level, level = e.level, secs = e.secs or 0, xp = e.xp or 0, quest = e.quest or 0, exact = e.exact == 1,
        t = e.t, rate = Leveling.Rate(e.xp, e.secs) }
    end
  end
  table.sort(out, function(a, b) return a.level < b.level end)
  local now = Snap.Get(db, "lvlnow", key)
  if now and now.level and not seen[now.level] and (now.max or 0) > 0 then
    out[#out + 1] = { id = now.level, level = now.level, secs = now.secs or 0, xp = now.xp or 0, max = now.max, quest = now.quest or 0,
      exact = now.exact == 1, t = now.t, rate = Leveling.Rate(now.xp, now.secs), current = true }
  end
  return out
end

-- Summering för en karaktär: { level, xp, max, secs, rate, eta (sekunder till nästa level i nuvarande takt),
-- levels = antal avklarade, total = spelad tid på dem + den pågående, avg = snitt-XP/h över allt, last = senaste ding }.
function Leveling.Summary(db, key)
  local rows = Leveling.Levels(db, key)
  if #rows == 0 then return nil end
  local s = { id = key, key = key, levels = 0, total = 0, xpTotal = 0 }
  for _, r in ipairs(rows) do
    s.total, s.xpTotal = s.total + r.secs, s.xpTotal + r.xp
    if r.current then
      s.level, s.xp, s.max, s.secs, s.rate = r.level, r.xp, r.max, r.secs, r.rate
      if r.rate and r.rate > 0 then s.eta = math.floor((r.max - r.xp) / r.rate * 3600) end
    else
      s.levels = s.levels + 1
      s.last = math.max(s.last or 0, r.t or 0)
      s.top = r.level
    end
  end
  s.level = s.level or (s.top and s.top + 1)
  s.avg = Leveling.Rate(s.xpTotal, s.total)
  return s
end

-- Alla karaktärer med något att visa, högsta leveln först. scope = nil | { account }.
function Leveling.Chars(db, scope)
  local keys, out = {}, {}
  for key in pairs(Snap.All(db, "lvlnow")) do keys[key] = true end
  for _, key in ipairs(Log.Keys(db, "lvl")) do keys[key] = true end
  for key in pairs(keys) do
    local ch = Snap.Get(db, "char", key)
    if not (db.hidden and db.hidden[key]) and (not scope or (ch and ch.account == scope.account)) then
      local s = Leveling.Summary(db, key)
      if s then out[#out + 1] = s end
    end
  end
  table.sort(out, function(a, b)
    if (a.level or 0) ~= (b.level or 0) then return (a.level or 0) > (b.level or 0) end
    return a.key < b.key
  end)
  return out
end

-- ---------------------------------------------------------------- målet: alla klasser till 60
-- Räknas i XP, inte i levels: level 59 kostar över 500 gånger mer än level 1, så "level 30 av 60" är långt
-- ifrån halvvägs. Per klass räknas karaktären som har kommit längst.
Leveling.GOAL = 60
Leveling.CLASSES = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }

-- XP som leveln kräver enligt Classic-formeln (stämmer med Forever: 14400 på 15, 44300 på 29, 106300 på 43,
-- sett i sparad data 2026-12-20). Det spelet själv har visat går före (Leveling.Costs).
function Leveling.XPFor(level)
  local diff = level <= 28 and 0 or level == 29 and 1 or level == 30 and 3 or level == 31 and 6 or 5 * (level - 30)
  return math.floor((8 * level + diff) * (45 + 5 * level) / 100 + 0.5) * 100
end

-- { [level] = XP som leveln kräver } för 1..cap-1, och { [level] = XP/h } där det finns avklarade levels med hel tid.
function Leveling.Costs(db, cap)
  local cost, xp, secs = {}, {}, {}
  for l = 1, cap - 1 do cost[l] = Leveling.XPFor(l) end
  for _, key in ipairs(Log.Keys(db, "lvl")) do
    local hidden = db.hidden and db.hidden[key]
    for _, e in ipairs(Log.List(db, "lvl", key)) do
      local l = e.level
      if l and cost[l] and (e.xp or 0) > 0 then
        cost[l] = e.xp
        if not hidden and e.exact == 1 and (e.secs or 0) >= 60 then
          xp[l], secs[l] = (xp[l] or 0) + e.xp, (secs[l] or 0) + e.secs
        end
      end
    end
  end
  for _, rec in pairs(Snap.All(db, "lvlnow")) do
    if rec.level and cost[rec.level] and (rec.max or 0) > 0 then cost[rec.level] = rec.max end
  end
  local rate = {}
  for l, x in pairs(xp) do rate[l] = x / secs[l] * 3600 end
  return cost, rate
end

-- Takten på en level: den uppmätta, annars närmaste level som har en. nil om inget är uppmätt.
local function rateAt(rate, level, cap)
  for d = 0, cap do
    local r = rate[level - d] or rate[level + d]
    if r and r > 0 then return r end
  end
end

-- Hur långt det är kvar till att varje klass har en karaktär på cap.
-- { cap, perClass (XP 1 -> cap), total, earned, left, pct (0-1), done (klasser klara), count (klasser),
--   secs (uppskattad speltid kvar, nil utan uppmätt takt),
--   classes = { { class, key, level, earned, left, pct, secs, done }, ... } längst kommen först; key = nil: ingen karaktär }
function Leveling.Goal(db, cap)
  cap = cap or Leveling.GOAL
  local cost, rate = Leveling.Costs(db, cap)
  local cum, perClass = {}, 0
  for l = 1, cap - 1 do cum[l] = perClass; perClass = perClass + cost[l] end
  local best = {}
  for key, ch in pairs(Snap.All(db, "char")) do
    if ch.class and not (db.hidden and db.hidden[key]) then
      local level, xp = tonumber(ch.level) or 1, 0
      local now = Snap.Get(db, "lvlnow", key)
      if now and (now.level or 0) >= level then level, xp = now.level, now.xp or 0 end
      local earned = level >= cap and perClass or math.min(perClass, cum[math.max(1, level)] + math.min(xp, cost[math.max(1, level)]))
      local b = best[ch.class]
      if not b or earned > b.earned or (earned == b.earned and key < b.key) then
        best[ch.class] = { class = ch.class, key = key, level = math.min(level, cap), xp = xp, earned = earned }
      end
    end
  end
  local g = { cap = cap, perClass = perClass, total = 0, earned = 0, done = 0, count = #Leveling.CLASSES, classes = {} }
  local timed = true
  for _, class in ipairs(Leveling.CLASSES) do
    local c = best[class] or { class = class, level = 1, xp = 0, earned = 0 }
    c.left, c.pct, c.done = perClass - c.earned, perClass > 0 and c.earned / perClass or 0, c.earned >= perClass
    if not c.done then
      local secs = 0
      for l = c.level, cap - 1 do
        local need = cost[l] - (l == c.level and math.min(c.xp, cost[l]) or 0)
        local r = rateAt(rate, l, cap)
        if not r then secs = nil break end
        secs = secs + need / r * 3600
      end
      c.secs = secs and math.floor(secs)
      if not secs then timed = false end
    else
      c.secs = 0
    end
    g.total, g.earned = g.total + perClass, g.earned + c.earned
    if c.done then g.done = g.done + 1 end
    g.classes[#g.classes + 1] = c
  end
  g.left, g.pct = g.total - g.earned, g.total > 0 and g.earned / g.total or 0
  if timed then
    g.secs = 0
    for _, c in ipairs(g.classes) do g.secs = g.secs + c.secs end
  end
  table.sort(g.classes, function(a, b)
    if a.earned ~= b.earned then return a.earned > b.earned end
    return a.class < b.class
  end)
  return g
end

-- ---------------------------------------------------------------- spelet
local cur          -- leveln som pågår för den inloggade: { level, xp, max, secs, quest, exact }
local lastAt       -- när spelad tid senast räknades upp
Leveling.state = function() return cur end

local function num(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, v = pcall(fn, ...)
  if not ok or (issecretvalue and issecretvalue(v)) then return nil end
  return tonumber(v)
end

-- Bilden sparas bara när något hänt (XP, level, /played, utloggning), inte för att tiden går: annars vore två
-- konton aldrig i synk. Tiden som gått sedan dess finns i cur och kommer med vid nästa sparning.
local function save(urgent)
  local db = ns.db
  if not db or not cur then return end
  local now = ns.Now()
  local key = ns.PlayerKey()
  Snap.Put(db, "lvlnow", key, { level = cur.level, xp = cur.xp, max = cur.max, secs = math.floor(cur.secs), quest = cur.quest,
    exact = cur.exact }, now)
  if ns.Comm then
    ns.Debounce(urgent and "LevelingPushNow" or "LevelingPush", urgent and 5 or Leveling.PUSH, function()
      local rec = ns.db and Snap.Get(ns.db, "lvlnow", key)
      if rec then ns.Comm.Push(Snap.Line("lvlnow", key, rec)) end
    end)
  end
  ns.Debounce("LevelingChanged", 1, function() ns:Fire("DataChanged") end)
end

-- Räknar upp spelad tid sedan förra avläsningen.
local function tally()
  local now = ns.Now()
  if cur and lastAt then
    local dt = now - lastAt
    if dt > 0 and dt <= Leveling.GAP then cur.secs = cur.secs + dt end
  end
  lastAt = now
end

-- Läser level och XP. XP-API:erna svarar 0 medan karaktären laddas och vid utloggning: då rörs inget.
function Leveling.Read()
  local db = ns.db
  if not db then return end
  local level, xp, max = num(UnitLevel, "player"), num(UnitXP, "player"), num(UnitXPMax, "player")
  if not level or level <= 0 or not max or max <= 0 or not xp then return end
  if type(IsPlayerAtEffectiveMaxLevel) == "function" then
    local ok, top = pcall(IsPlayerAtEffectiveMaxLevel)
    if ok and top == true then return end
  end
  tally()
  if not cur then
    local rec = Snap.Get(db, "lvlnow", ns.PlayerKey())
    if rec and rec.level == level then
      cur = { level = level, secs = rec.secs or 0, quest = rec.quest or 0, exact = rec.exact or 0 }
    else
      cur = { level = level, secs = 0, quest = 0, exact = 0 }   -- första gången, eller levlat utan addonen
    end
  elseif cur.level ~= level then
    cur = { level = level, secs = 0, quest = 0, exact = 0 }      -- en level som PLAYER_LEVEL_UP inte sa till om
  end
  local first, changed = not cur.saved, cur.xp ~= xp or cur.max ~= max
  cur.xp, cur.max = xp, max
  cur.saved = true
  if first or changed then save(first) end
end

-- Leveln som pågick är klar.
function Leveling.LevelUp(newLevel)
  local db = ns.db
  newLevel = tonumber(newLevel)
  if not db or not cur or not newLevel or newLevel <= cur.level then return end
  tally()
  local key, now = ns.PlayerKey(), ns.Now()
  if (cur.max or 0) > 0 then
    local e = Log.Append(db, "lvl", key, { level = cur.level, secs = math.floor(cur.secs), xp = cur.max, quest = cur.quest,
      exact = cur.exact }, now)
    if ns.Comm then ns.Comm.Push(Log.Line("lvl", key, e)) end
    if db.settings.debug then ns.Print(("leveling: level %d took %s"):format(cur.level, Store.FormatRemaining(cur.secs) or "0m")) end
  end
  -- den nya leveln räknas från noll, alltså exakt; XP läses när spelet har den (PLAYER_XP_UPDATE)
  cur = { level = newLevel, xp = 0, max = 0, secs = 0, quest = 0, exact = 1 }
  ns:Fire("DataChanged")
end

-- Spelets egen siffra för tid på leveln.
function Leveling.Played(levelTime)
  levelTime = tonumber(levelTime)
  if not cur or not levelTime or levelTime < 0 then return end
  cur.secs, cur.exact = levelTime, 1
  lastAt = ns.Now()
  save(true)
end

function Leveling.RequestPlayed()
  if type(RequestTimePlayed) == "function" then pcall(RequestTimePlayed) end
end

local f = CreateFrame("Frame")
Leveling.failedEvents = ns.W.RegisterEvents(f, { "PLAYER_XP_UPDATE", "PLAYER_LEVEL_UP", "TIME_PLAYED_MSG", "QUEST_TURNED_IN", "PLAYER_LOGOUT" })
f:SetScript("OnEvent", function(self, event, a, b)
  if not ns.db then return end
  if event == "PLAYER_XP_UPDATE" then
    if a == nil or a == "player" then Leveling.Read() end
  elseif event == "PLAYER_LEVEL_UP" then
    Leveling.LevelUp(a)
  elseif event == "TIME_PLAYED_MSG" then
    Leveling.Played(b)
  elseif event == "QUEST_TURNED_IN" then
    local xp = tonumber(b)
    if cur and xp and xp > 0 then cur.quest = (cur.quest or 0) + xp end
  elseif event == "PLAYER_LOGOUT" then
    tally()          -- XP läses inte här (API:erna svarar 0); bara tiden sparas
    save(true)
  end
end)

ns:On("Login", function()
  if C_Timer and C_Timer.After then
    C_Timer.After(4, function() Leveling.Read() end)
    C_Timer.After(9, function()
      if cur and cur.exact ~= 1 then Leveling.RequestPlayed() end
    end)
  end
end)
ns:On("Tick", function()
  if cur then tally() else Leveling.Read() end
end)
