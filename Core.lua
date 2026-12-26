local ADDON, ns = ...
-- Bylund Forever: guld, items, ledger, cooldowns och rested XP för alla karaktärer på alla WoW-konton, i ett
-- fönster. Ersätter CraftCooldowns, RestedAlts och Forever Profiteer (PLAN.md).
-- Byggd på BylundUI (inbäddad under Libs\BylundUI, fyller ns.W). Konventioner som i CraftCooldowns: ns.db =
-- SavedVariables, ns:On/ns:Fire = eventbuss, all UI-text på engelska (Locale.lua), spel-API via ns.Call (pcall).
-- Moduler registrerar sina dataset hos Store (Store.Register) och sin flik hos UI (ns.UI.pages).
local W = ns.W
local L = ns.L
local Store, Snap = ns.Store, ns.Snap
ns.Print = W.Printer(ADDON, "c79bff")
-- Annan UI-svit: Naowh Forever i första hand, annars EllesmereUI. Utseendet börjar vid PLAYER_LOGIN.
ns.skinSuite = W.UseNaowh(ADDON) and "naowh" or nil
if not ns.skinSuite then ns.skinSuite = W.UseEllesmere(ADDON) and "eui" or nil end
ns.euiRegistered = ns.skinSuite == "eui"
ns.ICON = "Interface\\AddOns\\BylundForever\\Media\\Icon.tga"

local function metaVersion()
  if C_AddOns and C_AddOns.GetAddOnMetadata then
    local ok, v = pcall(C_AddOns.GetAddOnMetadata, ADDON, "Version")
    if ok and type(v) == "string" and v ~= "" then return v end
  end
  return "0.1.0"
end
ns.VERSION = metaVersion()

local unpack = table.unpack or unpack
function ns.Call(fn, ...)
  if type(fn) ~= "function" then return false, "missing function" end
  local results = { pcall(fn, ...) }
  if not results[1] and ns.db and ns.db.settings.debug then ns.Print("|cffff4444" .. tostring(results[2]) .. "|r") end
  return unpack(results)
end

-- Servertid i epoch: samma klocka på alla konton.
function ns.Now()
  if GetServerTime then
    local ok, t = pcall(GetServerTime)
    if ok and type(t) == "number" and t > 0 then return t end
  end
  return time()
end

local DB_NAME = ADDON .. "DB"
-- Sidomenyn (v0.14.0) tar 172 px i bredd som flikarna under fönstret inte gjorde: sidorna är lika breda som förut.
ns.WINDOW_W, ns.WINDOW_H = 1112, 620
local DEFAULTS = {
  version = 1,
  window = { point = "CENTER", x = 0, y = 0, w = ns.WINDOW_W, h = ns.WINDOW_H, scale = 1 },
  sideMenu = true,                 -- fönstret har fått plats för sidomenyn (MakeRoomForMenu)
  tab = "home",
  theme = "forest",
  minimap = { hide = false, angle = 215 },
  account = {},                    -- { id, label } för det WoW-konto den här filen tillhör
  accounts = {},                   -- [id] = { label, lastSeen }
  hidden = {},                     -- [namn] = true: döljs i listorna
  trusted = {},                    -- [namn] = "manual" | "auto": får skicka data via addon-meddelanden (Comm.lua)
  pending = {},                    -- [namn] = { account, label, at }: okända som vill synka (Sync-fliken)
  snap = {},                       -- [dataset][namn] = ögonblicksbild (Store\Snap.lua)
  log = {},                        -- [dataset][namn] = { list } (Store\Log.lua)
  alias = {},                      -- [gammalt konto-id] = riktigt id (Import.Aliases)
  imported = {},                   -- vad som hämtats från de gamla addonerna (Import.lua)
  -- Overview-flikens val: konto ("all" eller id), karaktär, period (Gold.PERIODS), en linje per konto, släckta konton
  overview = { account = "all", period = "30d", perAccount = false, items = false, off = {} },
  tabsOff = {},                    -- [flik] = true: fliken är avstängd (Settings); UI.TabOn
  -- Valen på "Every change" och "By item": konto, period, grupp (Ledger.GROUPS eller "all"), minsta belopp, sökord, sortering
  ledgerUI = { account = "all", period = "30d", group = "all", min = 0,
    sort = { key = "when", desc = true }, itemSort = { key = "net", desc = true } },
  settings = {
    autoSync = true,               -- synk i spelet med betrodda karaktärer (Comm.lua)
    debug = false,
    itemTip = true,                -- vilka som har föremålet, i spelets föremålstooltips (ItemTip.lua)
    craftTip = true,               -- vilka som kan tillverka det eller lära sig receptet, på samma ställe
    mailWarn = true,               -- chattrad vid inloggning när brev med föremål snart går ut på någon karaktär
  },
  -- pop-upen "While you were away" (UI\Away.lua): plats, sedda brev [namn] = exp, senaste valet i "Remind me..."
  away = { window = { point = "CENTER", x = 0, y = 60 }, seen = {}, minutes = 30 },
  guide = { hidden = false },      -- "Getting started" på Home
  charactersUI = { showHidden = false, sort = { key = "seen", desc = true } },
  characterUI = { view = "gear", sort = { key = "value", desc = true } },   -- sidan för en karaktär: key = vilken, view = "gear" eller "items"
  -- Leveling-flikens val: karaktär (nil = alla), sortering
  levelingUI = { sort = { key = "level", desc = true }, levelSort = { key = "level", desc = true } },
  -- Sidan "What you gathered": vy ("items" | "sources" | "times"), vad (History.KINDS eller "all"), konto, period, sortering
  historyUI = { view = "items", what = "all", account = "all", period = "30d",
    sort = { key = "when", desc = true }, groupSort = { key = "value", desc = true }, itemSort = { key = "value", desc = true } },
  -- Items-flikens val: konto, plats (Inventory.LOCS eller "all"), sortering
  itemsUI = { account = "all", loc = "all", period = "30d", sort = { key = "value", desc = true } },
  -- Recipes-sidans val: yrke (skillLine) och karaktär, eller "all"; have = bara det materialen räcker till
  recipesUI = { prof = "all", char = "all", have = false, sort = { key = "name", desc = false } },
  -- Cooldowns-modulen (Modules\Cooldowns, från CraftCooldowns); posterna ligger i snap.cd
  cd = {
    popupSeen = {},                -- [Namn|cdKey] = expiresAt: pop-upen stängd för den
    ui = { sort = { key = "left", desc = false }, groupByAccount = false },
    probe = {},                    -- spellApiWorks (Scanner.lua)
    settings = {
      showShort = false,           -- cooldowns under 20 h
      readyOnly = false,
      alerts = true,               -- chattnotis vid inloggning och när en cooldown blir klar
      popup = true,                -- pop-up när något är klart
      ahCut = true,                -- vinst efter AH:s 5 %
      popupScope = "all",          -- "all" | "account" | "character"
      sound = true,
    },
  },
  -- Rested-modulen (Modules\Rested, från RestedAlts); posterna ligger i snap.rested
  rested = {
    popupSeen = {},                -- [namn] = märke: pop-upen stängd för den bilden
    ui = { sort = { key = "left", desc = false }, groupByAccount = false },
    settings = {
      hideMaxed = true,            -- karaktärer på högsta nivån samlar ingen rested
      alerts = true,               -- chattrad vid inloggning och när en karaktär slår i taket
      popup = true,                -- pop-up när någon är full eller snart full
      warnHours = 24,              -- pop-upen tar med dem som är inom så många timmar från taket (0 = bara fulla)
      sound = true,
    },
  },
}

local bus = W.EventBus(function(err) ns.Print("|cffff4444" .. tostring(err) .. "|r") end)
function ns:On(name, fn) bus:On(name, fn) end
function ns:Fire(name, ...) bus:Fire(name, ...) end

local pending = {}
function ns.Debounce(key, delay, fn)
  if pending[key] then return end
  pending[key] = true
  if C_Timer and C_Timer.After then
    C_Timer.After(delay or 0.2, function() pending[key] = nil; fn() end)
  else
    pending[key] = nil; fn()
  end
end

-- ---------------------------------------------------------------- den inloggade karaktären
-- Hela namnet "Förnamn Efternamn". UnitNameUnmodified ger (förnamn, efternamn) på Forever; UnitName som reserv.
-- UnitFullName används inte: på Forever är dess andra värde efternamnet, inte realm.
function ns.PlayerName()
  local fn = UnitNameUnmodified or UnitName
  if not fn then return "Unknown" end
  local ok, first, surname = pcall(fn, "player")
  if not ok then return "Unknown" end
  local sep = Constants and Constants.CharacterNameSeparatorConsts
    and Constants.CharacterNameSeparatorConsts.CHARACTERNAME_SURNAME_SEPARATOR or " "
  local ok2, full = pcall(Store.FullName, first, surname, sep)   -- secret values kan inte slås ihop
  return (ok2 and full) or (type(first) == "string" and first) or "Unknown"
end

function ns.PlayerKey() return Store.CharKey(ns.PlayerName()) end

-- Skriver den inloggade karaktärens "char"-bild (klass, faktion, nivå, konto). Inte vid PLAYER_LOGOUT: där
-- svarar Forever med nollor för nivå och XP.
function ns.UpdatePlayer()
  local db = ns.db
  if not db then return end
  local key = ns.PlayerKey()
  if key == "Unknown" then return end
  local old = Snap.Get(db, "char", key) or {}
  local class = UnitClass and select(2, UnitClass("player"))
  local faction = UnitFactionGroup and UnitFactionGroup("player")
  local level = UnitLevel and tonumber(UnitLevel("player"))
  local rec = {
    name = key,
    class = class or old.class,
    faction = (faction == "Alliance" or faction == "Horde") and faction or old.faction,
    account = db.account.id,
    accountLabel = db.account.label,
    level = (level and level > 0) and level or old.level,
  }
  local same = old.t ~= nil
  for _, f in ipairs(Store.CHAR.fields) do
    if rec[f[1]] ~= old[f[1]] then same = false end
  end
  if same then return end   -- inget nytt: ingen ny tid, så de andra kontona inte får samma post igen
  Snap.Put(db, "char", key, rec, ns.Now())
  ns:Fire("DataChanged")
  ns:Fire("LocalChanged", "char")
end

-- Kontots visningsnamn: det användaren skrivit, annars "Account 3f2a".
function ns.AccountLabel(id)
  local db = ns.db
  if id == db.account.id and db.account.label and db.account.label ~= "" then return db.account.label end
  local a = db.accounts[id or ""]
  if a and a.label and a.label ~= "" then return a.label end
  return "Account " .. tostring(id or "?"):sub(1, 4)
end

function ns.SetAccountLabel(text)
  local db = ns.db
  text = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")
  db.account.label = text ~= "" and text or nil
  db.accounts[db.account.id] = db.accounts[db.account.id] or {}
  db.accounts[db.account.id].label = db.account.label
  ns.UpdatePlayer()   -- etiketten följer med karaktärsposten i synken
  ns:Fire("DataChanged")
end

-- "1 character", "3 characters".
function ns.Plural(n, one, many) return ("%d %s"):format(n, n == 1 and one or many) end

-- Antal karaktärer och konton (för statusraden och Settings).
function ns.Counts()
  local chars, accounts, n = 0, {}, 0
  for _, ch in pairs(Snap.All(ns.db, "char")) do
    chars = chars + 1
    if not accounts[ch.account or "?"] then accounts[ch.account or "?"] = true; n = n + 1 end
  end
  return chars, n
end

-- En sparfil från tiden med flikar (före v0.14.0): bredare fönster, och det öppnas på Home första gången.
local function MakeRoomForMenu(db)
  if db.sideMenu or type(db.window) ~= "table" then return end
  if db.window.w then db.window.w = math.max(1052, db.window.w + 172) end
  if db.window.h then db.window.h = math.max(560, db.window.h + 20) end
  db.tab = "home"
end

local function InitDB()
  if ns.db then return end
  if type(_G[DB_NAME]) ~= "table" then _G[DB_NAME] = {} end
  local db = _G[DB_NAME]
  local fresh = type(db.account) ~= "table" or not db.account.id
  MakeRoomForMenu(db)
  W.CopyDefaults(db, DEFAULTS)
  ns.db = db
  -- första gången: samma konto-id, kontonamn och betrodda som i CraftCooldowns/RestedAlts, så de andra kontona
  -- känner igen det här kontot direkt
  if fresh and ns.Import then ns.Import.Identity(db) end
  if not db.account.id then
    db.account.id = Store.NewAccountId(function(n) return math.random(n) end)
  end
  db.accounts[db.account.id] = db.accounts[db.account.id] or {}
  if db.account.label then db.accounts[db.account.id].label = db.account.label end
  db.addonVersion = ns.VERSION   -- så sparfilen visar vilken version som körde
  ns:Fire("Loaded")
  -- cooldowns och rested från de gamla addonerna, så länge de är påslagna (nyast vinner, så det är ofarligt)
  if ns.Import then ns.Import.Data(db) end
  -- ny i 0.18.0: den som hade stängt av båda de gamla pop-uperna får ingen för breven heller
  if db.settings.mailPopup == nil then db.settings.mailPopup = (db.cd.settings.popup or db.rested.settings.popup) and true or false end
end
ns.InitDB = InitDB

-- Tar bort allt utom konto-id:t (så de andra kontona känner igen det här kontot även efteråt).
function ns.ResetDB()
  local id = ns.db and ns.db.account.id
  _G[DB_NAME] = { account = { id = id }, imported = { identity = "reset" } }
  ns.db = nil
  InitDB()
  ns.UpdatePlayer()
  ns:Fire("Reset")               -- modulerna läser den inloggade karaktären igen
  ns:Fire("DataChanged")
  ns:Fire("SyncChanged")
end

-- ---------------------------------------------------------------- events
local f = CreateFrame("Frame")
ns.eventFrame = f
ns.failedEvents = W.RegisterEvents(f, { "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_LEVEL_UP", "CHAT_MSG_ADDON",
  "PLAYER_REGEN_ENABLED" })
f:SetScript("OnEvent", function(self, event, ...)
  local arg1 = ...
  if event == "ADDON_LOADED" then
    if arg1 == ADDON then InitDB() end
    return
  elseif event == "PLAYER_LOGIN" then
    InitDB()
    W.ApplyTheme(ns.db.theme)
    ns.minimap = W.MinimapButton(ADDON, ns.ICON, ns.db.minimap, {
      onClick = function() ns.UI:Toggle() end,
      tooltip = function(tt) ns.UI:FillTooltip(tt) end,
      hiddenMessage = L.MINIMAP_HIDDEN,
      print = ns.Print,
    })
    ns.UpdatePlayer()
    ns:Fire("Login")
    if C_Timer and C_Timer.After then
      C_Timer.After(3, function() ns.UpdatePlayer() end)   -- klass och nivå är inte alltid klara vid PLAYER_LOGIN
      C_Timer.NewTicker(30, function() ns:Fire("Tick") end)
    end
    return
  end
  if not ns.db then return end
  if event == "CHAT_MSG_ADDON" then
    if ns.Comm then ns.Comm.OnMessage(...) end
  elseif event == "PLAYER_LEVEL_UP" then
    if C_Timer and C_Timer.After then C_Timer.After(1, function() ns.UpdatePlayer() end) end
  elseif event == "PLAYER_REGEN_ENABLED" then
    ns:Fire("CombatEnd")
  end
end)

-- /bylund (och /bf) är reserven; fönstret och minimap-knappen är det vanliga sättet.
W.Slash("BYLUNDFOREVER", { "/bylund", "/bf", "/bylundforever" }, function(cmd, arg)
  if not ns.db then InitDB() end
  if cmd == "" then
    ns.UI:Toggle()
  elseif cmd == "minimap" then
    if ns.minimap then ns.minimap:Show() end
  elseif cmd == "sync" then
    ns.UI:ShowTab("sync")
  elseif cmd == "raids" then
    ns.Lockouts.Report()
  elseif cmd == "debug" then
    ns.db.settings.debug = not ns.db.settings.debug
    ns.Print("debug " .. (ns.db.settings.debug and "on" or "off"))
  else
    ns.Print("/bylund | sync | raids | debug | minimap")
  end
end)
