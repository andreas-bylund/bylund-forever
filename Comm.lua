local ADDON, ns = ...
-- Comm: synk i spelet mellan egna konton via addon-meddelanden (prefix BYFV). Samma grund som CraftCooldowns
-- (WHISPER mellan egna konton, mål i länkformen "Förnamn-Efternamn", verifierat där 2026-11-23), men för alla
-- dataset som registrerats hos Store.
--
-- Meddelanden (alla < 255 byte):
--   HELLO;<konto-id>;<kontonamn>;<version>    "jag är online" (vid inloggning, "Sync now", till betrodda + GUILD)
--   HI;<konto-id>;<kontonamn>;<version>       svar på HELLO
--   D;<typ>;<id>;<i>;<n>;<bit>                 data i bitar: typ SUM, DIG eller REC (Store\Sync.lua)
-- Flöde: A HELLO -> B. B svarar HI och skickar SUM. A skickar SUM när HI kommer. Den som får en SUM skickar DIG för
-- de dataset som skiljer. Den som får en DIG skickar REC med det motparten saknar. Egna ändringar skickas som REC
-- till peers som är online.
-- Två köer: "hi" (hälsningar, sammanfattningar, egna ändringar) går före "lo" (gammal historik som fylls på).
-- Spelet släpper bara igenom ett visst antal addon-meddelanden; ett som nekas ("throttle") ligger kvar i kön och
-- provas igen. Kön pausar i strid.
-- Säkerhet: HELLO/HI/D tas bara emot från betrodda karaktärer (db.trusted). En okänd avsändare hamnar i
-- db.pending tills användaren godkänner i Sync-fliken. Karaktärer på andra konton som en betrodd peer skickar
-- poster för blir betrodda automatiskt ("auto"), så man behöver bara lägga till en karaktär per konto.
local Store, Sync = ns.Store, ns.Sync
local L = ns.L
local Comm = {}
ns.Comm = Comm
Comm.PREFIX = "BYFV"
Comm.CHUNK = 220            -- byte nyttolast per meddelande ("D;REC;<id>;<i>;<n>;" tar resten upp till 255)
Comm.BUNDLE = 3300          -- byte per bunt rader (15 meddelanden)
Comm.ONLINE_FOR = 3600      -- s: en peer räknas som online så länge sedan den hördes
Comm.COMPARE_EVERY = 600    -- s: så ofta två konton som är online jämför sammanfattningar igen (Comm.Compare)
Comm.STALE_AFTER = 3600     -- s: ett konto som inte synkat på så länge nämns i statusraden (Comm.Stale)
Comm.peers = {}             -- [nyckel] = { heard = t, offline = bool } (bara denna session)
Comm.hi, Comm.lo = {}, {}
Comm.stats = { sent = 0, received = 0, throttled = 0, snaps = 0, logs = 0 }
local buffers = {}          -- [avsändare|id] = { n, parts, kind, count }
local recentTargets = {}    -- [namn] = t: nyligen whispade (för offline-filtret)
local asked = {}            -- [nyckel] = true: notis om pending skriven denna session

local registered
function Comm.Register()
  if registered then return registered end
  if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
    local ok, res = ns.Call(C_ChatInfo.RegisterAddonMessagePrefix, Comm.PREFIX)
    registered = ok and (res == true or res == 0 or res == nil)
  end
  return registered
end

-- Forever: whisper-målet skrivs i länkformen "Förnamn-Efternamn".
function Comm.WhisperTarget(name)
  if type(name) ~= "string" then return name end
  local first, surname = name:match("^(%S+) (%S+)$")
  if first then return first .. "-" .. surname end
  return name
end

-- Skickar direkt. Returnerar true, eller false + orsak; "throttle" betyder försök igen senare.
local function sendNow(text, channel, target)
  if not (C_ChatInfo and C_ChatInfo.SendAddonMessage) then return false, "no SendAddonMessage" end
  if channel == "WHISPER" then
    target = Comm.WhisperTarget(target)
    recentTargets[target] = GetTime and GetTime() or 0
    recentTargets[Store.NormalizeName(target) or target] = recentTargets[target]
  end
  local ok, res = ns.Call(C_ChatInfo.SendAddonMessage, Comm.PREFIX, text, channel, target)
  if not ok then return false, tostring(res) end
  -- retail: Enum.SendAddonMessageResult (0 = Success, 3 = AddonMessageThrottle, 8 = ChannelThrottle)
  if res == nil or res == true or res == 0 then return true end
  if res == 3 or res == 8 then return false, "throttle" end
  return false, "result " .. tostring(res)
end

local function inCombat() return InCombatLockdown and InCombatLockdown() and true or false end

-- Kön: ett meddelande var 0,25 s. Ett nekat meddelande provas igen efter 1 s och tappas aldrig; ett som
-- misslyckas av annan orsak tas bort. Meddelanden till en peer som gått offline kastas.
local pumping
local function pump()
  local q = Comm.hi[1] and Comm.hi or Comm.lo
  local item = q[1]
  if not item then pumping = false; ns:Fire("SyncProgress"); return end
  local wait = 0.25
  if inCombat() then
    wait = 2
  elseif item.channel == "WHISPER" and Comm.peers[item.target] and Comm.peers[item.target].offline then
    table.remove(q, 1)
    wait = 0
  else
    local ok, err = sendNow(item.text, item.channel, item.target)
    if ok then
      table.remove(q, 1)
      Comm.stats.sent = Comm.stats.sent + 1
    elseif err == "throttle" then
      Comm.stats.throttled = Comm.stats.throttled + 1
      wait = 1
    else
      table.remove(q, 1)
    end
  end
  if (#Comm.hi + #Comm.lo) % 20 == 0 then ns:Fire("SyncProgress") end
  if wait > 0 and C_Timer and C_Timer.After then C_Timer.After(wait, pump) return end
  return pump()
end

function Comm.Send(text, channel, target, low)
  local q = low and Comm.lo or Comm.hi
  q[#q + 1] = { text = text, channel = channel, target = target }
  if not pumping then pumping = true; pump() end
end

function Comm.QueueLength() return #Comm.hi + #Comm.lo end

local msgId = 0
function Comm.SendData(kind, payload, target, low)
  msgId = msgId + 1
  local parts = Store.Chunk(payload, Comm.CHUNK)
  for i, part in ipairs(parts) do
    Comm.Send(("D;%s;%d;%d;%d;%s"):format(kind, msgId, i, #parts, part), "WHISPER", target, low)
  end
end

-- Rader som REC, i buntar. De första (bilder och det nyaste) går i den snabba kön, resten i den långsamma.
function Comm.SendLines(lines, target)
  for i, bundle in ipairs(Sync.Bundles(lines, Comm.BUNDLE)) do
    Comm.SendData("REC", bundle, target, i > 2)
  end
end

local function label() return (ns.db.account.label or ""):gsub(";", "") end

-- ---------------------------------------------------------------- vem är vem
function Comm.IsTrusted(key) return ns.db.trusted[key] ~= nil end

function Comm.PeerStatus(key)
  local p = Comm.peers[key]
  if not p then return nil end
  if p.offline then return "offline", p.heard end
  if p.heard and ns.Now() - p.heard <= Comm.ONLINE_FOR then return "online", p.heard end
  return nil, p.heard
end

local function heard(key)
  Comm.peers[key] = Comm.peers[key] or {}
  Comm.peers[key].heard = ns.Now()
  Comm.peers[key].offline = nil
end

-- Betrodda karaktärer på andra konton (de enda det är meningsfullt att whispa).
function Comm.Targets()
  local db = ns.db
  local own = db.account.id
  local me = ns.PlayerKey()
  local out = {}
  for key in pairs(db.trusted) do
    local rec = ns.Snap.Get(db, "char", key)
    if key ~= me and not (rec and rec.account == own) then out[#out + 1] = key end
  end
  table.sort(out)
  return out
end

function Comm.OnlineCount()
  local n = 0
  for _, key in ipairs(Comm.Targets()) do
    if Comm.PeerStatus(key) == "online" then n = n + 1 end
  end
  return n
end

function Comm.Trust(key, how)
  local db = ns.db
  if key == ns.PlayerKey() then return false end
  db.trusted[key] = how or "manual"
  local p = db.pending[key]
  if p and p.account and (p.label or "") ~= "" then
    db.accounts[p.account] = db.accounts[p.account] or {}
    db.accounts[p.account].label = p.label
  end
  db.pending[key] = nil
  ns:Fire("SyncChanged")
  return true
end
function Comm.Untrust(key)
  ns.db.trusted[key] = nil
  Comm.peers[key] = nil
  ns:Fire("SyncChanged")
end
function Comm.Ignore(key)
  ns.db.pending[key] = nil
  ns:Fire("SyncChanged")
end

-- Lägg till en karaktär för hand (Sync-fliken): betrodd direkt, och den får ett HELLO.
function Comm.Add(name)
  name = Store.NormalizeName(name)
  if not name then return false, L.SYNC_BAD_NAME end
  local key = Store.CharKey(name)
  if key == ns.PlayerKey() then return false, L.SYNC_SELF end
  Comm.Trust(key, "manual")
  Comm.Hello(key)
  return true
end

-- ---------------------------------------------------------------- skicka
-- public = går till hela guilden: då följer kontonamnet inte med
local function greeting(kind, public) return ("%s;%s;%s;%s"):format(kind, ns.db.account.id, public and "" or label(), ns.VERSION) end

function Comm.Hello(key)
  Comm.Register()
  if Comm.peers[key] then Comm.peers[key].offline = nil end   -- prova igen: den kan ha loggat in
  Comm.Send(greeting("HELLO"), "WHISPER", key)
end

function Comm.HelloAll()
  if not ns.db.settings.autoSync then return 0 end
  local n = 0
  for _, key in ipairs(Comm.Targets()) do Comm.Hello(key); n = n + 1 end
  if IsInGuild and IsInGuild() then
    Comm.Register()
    Comm.Send(greeting("HELLO", true), "GUILD")
  end
  return n
end

function Comm.SendSummary(key)
  Comm.peers[key] = Comm.peers[key] or {}
  Comm.peers[key].summed = ns.Now()
  Comm.SendData("SUM", Sync.Summary(ns.db, ns.Now()), key)
end

-- Jämför igen med de peers som är online. Sammanfattningar byttes annars bara vid inloggning, så det som inte
-- skickas direkt när det ändras (t.ex. det som skrevs vid en utloggning) låg kvar olika tills någon loggade in igen.
-- Två konton med samma data byter bara sammanfattningen (två meddelanden åt varje håll).
function Comm.Compare(now)
  if not ns.db or not ns.db.settings.autoSync or Comm.QueueLength() > 0 then return 0 end
  local n = 0
  for _, key in ipairs(Comm.Targets()) do
    local p = Comm.peers[key]
    if p and Comm.PeerStatus(key) == "online" and now - (p.summed or 0) >= Comm.COMPARE_EVERY then
      Comm.SendSummary(key)
      n = n + 1
    end
  end
  return n
end

-- När ett annat konto senast var i fas med det här: db.accounts[id].syncedAt. Sätts när dess sammanfattning är
-- lika med vår, eller när poster från det tagits emot.
function Comm.MarkSynced(key, now)
  local db = ns.db
  local rec = ns.Snap.Get(db, "char", key)
  local acct = rec and rec.account
  if not acct or acct == "" or acct == db.account.id then return end
  db.accounts[acct] = db.accounts[acct] or {}
  db.accounts[acct].syncedAt = now
end

-- Andra konton vars data här kan vara gammal: { id, label, at } för dem som inte synkat på STALE_AFTER sekunder
-- (at = nil: aldrig sedan den här versionen). Äldst först.
function Comm.Stale(now)
  local db = ns.db
  local seen, out = {}, {}
  for key, rec in pairs(ns.Snap.All(db, "char")) do
    local id = rec.account
    if id and id ~= "" and id ~= db.account.id and not seen[id] then
      seen[id] = true
      local at = db.accounts[id] and tonumber(db.accounts[id].syncedAt) or nil
      if not at or now - at > Comm.STALE_AFTER then out[#out + 1] = { id = id, label = ns.AccountLabel(id), at = at } end
    end
  end
  table.sort(out, function(a, b)
    if (a.at or 0) ~= (b.at or 0) then return (a.at or 0) < (b.at or 0) end
    return a.label < b.label
  end)
  return out
end

-- Egna ändringar till alla peers som är online. Moduler anropar Comm.Push med färdiga rader (Snap.Line/Log.Line);
-- de samlas i några sekunder så en skur av ändringar blir ett fåtal meddelanden.
local outbox = {}
function Comm.Push(line)
  if not ns.db or not ns.db.settings.autoSync then return end
  outbox[#outbox + 1] = line
  ns.Debounce("CommPush", 3, function()
    local lines = outbox
    outbox = {}
    for _, key in ipairs(Comm.Targets()) do
      if Comm.PeerStatus(key) == "online" then Comm.SendLines(lines, key) end
    end
  end)
end

-- ---------------------------------------------------------------- hastighetstest
-- Mäter hur fort spelet släpper igenom addon-meddelanden: n meddelanden "T;<i>;<n>;<fyllning>" i fulla längden till
-- en peer, som svarar "TR;<antal mottagna>" när det sista kommit. done(result) får { n, seconds, throttled, arrived }.
Comm.TEST_COUNT = 120
local test, testGot = nil, {}
function Comm.SpeedTest(key, done, n)
  if test then return false end
  n = n or Comm.TEST_COUNT
  test = { key = key, n = n, start = ns.Now(), throttled = Comm.stats.throttled, done = done }
  local pad = ("x"):rep(230)
  for i = 1, n do Comm.Send(("T;%d;%d;%s"):format(i, n, pad), "WHISPER", key, true) end
  local function finish(arrived)
    if not test then return end
    local t = test
    test = nil
    if t.done then
      t.done({ n = t.n, seconds = math.max(1, (t.sentAt or ns.Now()) - t.start), throttled = Comm.stats.throttled - t.throttled, arrived = arrived })
    end
  end
  test.finish = finish
  local function watch()
    if not test then return end
    if Comm.QueueLength() == 0 and not test.sentAt then
      test.sentAt = ns.Now()
      C_Timer.After(8, function() finish(nil) end)   -- inget svar: rapportera ändå
      return
    end
    if not test.sentAt then C_Timer.After(1, watch) end
  end
  if C_Timer and C_Timer.After then C_Timer.After(1, watch) else finish(nil) end
  return true
end

-- ---------------------------------------------------------------- ta emot
local function onData(key, kind, payload)
  local db = ns.db
  local now = ns.Now()
  if kind == "SUM" then
    local differ = Sync.Differing(db, payload, now)
    if #differ > 0 then Comm.SendData("DIG", Sync.Digest(db, differ, now), key) else Comm.MarkSynced(key, now); ns:Fire("SyncChanged") end
  elseif kind == "DIG" then
    local lines = Sync.Answer(db, payload, now, { skipKey = key })
    if #lines > 0 then Comm.SendLines(lines, key) end
  elseif kind == "REC" then
    local own, me = db.account.id, ns.PlayerKey()
    local snaps, logs = Sync.Apply(db, payload, now, {
      skipKey = me,
      onSnap = function(ds, k, rec)
        -- en karaktär på ett annat konto som en betrodd peer känner till blir betrodd
        if ds == "char" and rec.account ~= own and not db.trusted[k] and k ~= me then
          db.trusted[k] = "auto"
          db.pending[k] = nil
        end
      end,
    })
    Comm.stats.snaps, Comm.stats.logs = Comm.stats.snaps + snaps, Comm.stats.logs + logs
    Comm.MarkSynced(key, now)
    if snaps + logs > 0 then
      ns.Debounce("CommGot", 1, function()
        ns:Fire("DataChanged")
        ns:Fire("SyncChanged")
      end)
      if db.settings.debug then ns.Print(L.SYNC_GOT:format(snaps, logs, key)) end
    end
  end
end

function Comm.OnMessage(prefix, text, channel, sender)
  if prefix ~= Comm.PREFIX or type(text) ~= "string" or not ns.db then return end
  sender = Store.NormalizeName(sender) or sender   -- Forever: "Förnamn Efternamn"
  local db = ns.db
  local key = Store.CharKey(sender)
  if key == ns.PlayerKey() then return end   -- eget eko (GUILD)
  local kind, rest = text:match("^(%u+);(.*)$")
  if not kind then return end
  Comm.stats.received = Comm.stats.received + 1

  if kind == "HELLO" or kind == "HI" then
    local acct, lbl = rest:match("^([^;]*);?([^;]*)")
    if not acct or acct == "" or acct == db.account.id then return end
    if lbl and lbl ~= "" and db.trusted[key] then   -- en okänd får inte namnge konton
      db.accounts[acct] = db.accounts[acct] or {}
      db.accounts[acct].label = lbl
    end
    if not db.trusted[key] then
      -- via GUILD kan vem som helst med addonen höras; bara ett whisper (någon som skrivit vårt namn) blir en fråga
      if channel ~= "WHISPER" then return end
      db.pending[key] = { account = acct, label = lbl, at = ns.Now() }
      if not asked[key] then
        asked[key] = true
        ns.Print(L.SYNC_ASK_PRINT:format(sender, (lbl and lbl ~= "") and lbl or acct:sub(1, 4)))
      end
      ns:Fire("SyncChanged")
      return
    end
    if not db.settings.autoSync then return end
    heard(key)
    if kind == "HELLO" then Comm.Send(greeting("HI"), "WHISPER", key) end
    Comm.SendSummary(key)
    ns:Fire("SyncChanged")
  elseif kind == "T" then
    if not db.trusted[key] then return end
    local i, n = rest:match("^(%d+);(%d+);")
    i, n = tonumber(i), tonumber(n)
    if not i then return end
    if i == 1 then testGot[key] = 0 end
    testGot[key] = (testGot[key] or 0) + 1
    if i == n then
      Comm.Send(("TR;%d"):format(testGot[key]), "WHISPER", key)
      testGot[key] = nil
    end
  elseif kind == "TR" then
    if test and test.key == key then
      test.sentAt = test.sentAt or ns.Now()
      test.finish(tonumber(rest))
    end
  elseif kind == "D" then
    if not db.trusted[key] or not db.settings.autoSync then return end
    local dkind, id, i, n, part = rest:match("^(%u+);(%d+);(%d+);(%d+);(.*)$")
    i, n = tonumber(i), tonumber(n)
    if not dkind or not i or not n or n < 1 or n > 400 or i > n or i < 1 then return end
    heard(key)
    local bkey = key .. "|" .. id
    local b = buffers[bkey]
    if not b then b = { n = n, parts = {}, count = 0, kind = dkind }; buffers[bkey] = b end
    if not b.parts[i] then b.parts[i] = part; b.count = b.count + 1 end
    if b.count == b.n then
      buffers[bkey] = nil
      onData(key, dkind, table.concat(b.parts))
    end
  end
end

-- ---------------------------------------------------------------- offline-filter
-- "No player named 'X' is currently playing." efter en whisper till en egen karaktär som inte är inloggad.
function Comm.FilterSystem(_, _, msg)
  if type(msg) ~= "string" or not ERR_CHAT_PLAYER_NOT_FOUND_S then return false end
  local now = GetTime and GetTime() or 0
  for name, at in pairs(recentTargets) do
    if now - at > 10 then
      recentTargets[name] = nil
    elseif msg == ERR_CHAT_PLAYER_NOT_FOUND_S:format(name) then
      local key = Store.NormalizeName(name) or name
      Comm.peers[key] = Comm.peers[key] or {}
      Comm.peers[key].offline = true
      ns:Fire("SyncChanged")
      return true
    end
  end
  return false
end

-- Den inloggade karaktärens "char"-bild ändrades (nivå, kontonamn): skicka den.
ns:On("LocalChanged", function(ds)
  if ds ~= "char" or not ns.db then return end
  local key = ns.PlayerKey()
  local rec = ns.Snap.Get(ns.db, "char", key)
  if rec then Comm.Push(ns.Snap.Line("char", key, rec)) end
end)

ns:On("Tick", function() Comm.Compare(ns.Now()) end)

ns:On("Login", function()
  Comm.Register()
  local add = (ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter) or ChatFrame_AddMessageEventFilter
  if add then pcall(add, "CHAT_MSG_SYSTEM", Comm.FilterSystem) end
  if C_Timer and C_Timer.After then C_Timer.After(6, function() Comm.HelloAll() end) end
end)
