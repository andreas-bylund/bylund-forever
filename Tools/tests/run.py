# Kör Bylund Forever-testerna utanför spelet: Python + lupa (pip install lupa) mot ett mockat WoW-API
# (mock_wow.lua från BylundUI + mock_bf.lua för spelaren och addon-meddelanden).
#   python Tools/tests/run.py
# Tre delar:
#   1. unit.lua      Store, Snap, Log, Sync, import, fönstret (en Lua-miljö); home.lua sidomenyn och Home
#   2. synk          tre Lua-miljöer = tre WoW-konton; Python bär meddelandena mellan dem
#   3. run_naowh.lua Naowh Forever-utseendet med en mockad NaowhForever
import os, sys
from lupa import LuaRuntime

HERE = os.path.dirname(os.path.abspath(__file__))
ADDON_DIR = os.path.dirname(os.path.dirname(HERE))


def read(name):
    return open(os.path.join(HERE, name), encoding="utf-8").read()


def runtime(first="Bylund", surname="Priest", cls="PRIEST", no_login=False, preload=None):
    lua = LuaRuntime(unpack_returned_tuples=True)
    g = lua.globals()
    g.ADDON_DIR = ADDON_DIR.replace("\\", "/")
    g.ADDON_NAME = os.path.basename(ADDON_DIR)
    g.MOCK_PATH = os.path.join(HERE, "mock_wow.lua").replace("\\", "/")
    g.MOCK_BF_PATH = os.path.join(HERE, "mock_bf.lua").replace("\\", "/")
    g.PLAYER_FIRST, g.PLAYER_SURNAME, g.PLAYER_CLASS = first, surname, cls
    g.NO_LOGIN = no_login
    if preload:
        lua.execute(preload)
    lua.execute(read("boot.lua"))
    return lua


# ---------------------------------------------------------------- 1. enhetstester
OLD_DB = """
PRELOAD = function()
  -- det gamla CraftCooldowns på det här kontot: konto-id, namn, betrodda (en med gammal nyckelform), dolda
  _G.CraftCooldownsDB = { account = { id = "aaaaaaaa", label = "FIRSTACC" },
    accounts = { aaaaaaaa = { label = "FIRSTACC" }, bbbbbbbb = { label = "Second" } },
    trusted = { ["Bylund Mage"] = "manual", ["Bylund Rogue"] = "auto", ["Bylund Priest-Priest"] = "auto" },
    hidden = { ["Bylund Bank"] = true }, chars = {} }
end
"""
ok = True
try:
    lua = runtime(no_login=True, preload=OLD_DB)
    ok = bool(lua.execute(read("unit.lua")))
except Exception as e:
    print("LUA ERROR (unit):", e)
    ok = False

# ---------------------------------------------------------------- 1a. sidomenyn och Home
try:
    lua = runtime(no_login=True)
    ok = bool(lua.execute(read("home.lua"))) and ok
except Exception as e:
    print("LUA ERROR (home):", e)
    ok = False

# ---------------------------------------------------------------- 1b. modulerna Cooldowns och Rested
OLD_DATA = """
PRELOAD = function()
  local t = mock.now()
  _G.CraftCooldownsDB = { account = { id = "aaaaaaaa", label = "Main" }, accounts = { aaaaaaaa = { label = "Main" }, bbbbbbbb = { label = "Second" } },
    trusted = { ["Bylund Mage"] = "manual" }, hidden = {},
    settings = { popupScope = "all", ahCut = false, snoozeMinutes = 60 }, ui = { groupByAccount = true },
    chars = {
      ["Bylund Mage"] = { name = "Bylund Mage", realm = "", class = "MAGE", faction = "Alliance", account = "bbbbbbbb", accountLabel = "Second",
        updatedAt = t - 3600, cds = { ["alch-transmute"] = { expiresAt = t - 100, spellID = 17187 }, ["tail-mooncloth"] = { expiresAt = t + 7200, spellID = 18560 } } },
      ["Old-Realm"] = { name = "Old", realm = "Realm", class = "MAGE", updatedAt = t - 5, cds = {} },
    } }
  _G.RestedAltsDB = { account = { id = "aaaaaaaa", label = "Main" }, settings = { warnHours = 12, hideMaxed = false },
    chars = {
      ["Bylund Mage"] = { name = "Bylund Mage", realm = "", class = "MAGE", faction = "Alliance", account = "bbbbbbbb", accountLabel = "Second",
        updatedAt = t - 3600, level = 30, xp = 100, xpMax = 1000, rested = 1500, resting = true, wr = 0 },
    } }
end
"""
try:
    lua = runtime(preload=OLD_DATA)
    ok = bool(lua.execute(read("modules.lua"))) and ok
except Exception as e:
    print("LUA ERROR (modules):", e)
    ok = False

# ---------------------------------------------------------------- 1c. guld, grafen, Overview, glömda karaktärer
try:
    lua = runtime()
    ok = bool(lua.execute(read("gold.lua"))) and ok
except Exception as e:
    print("LUA ERROR (gold):", e)
    ok = False

# ---------------------------------------------------------------- 1i. levling
try:
    lua = runtime()
    ok = bool(lua.execute(read("leveling.lua"))) and ok
except Exception as e:
    print("LUA ERROR (leveling):", e)
    ok = False

# ---------------------------------------------------------------- 1g. import från Forever Profiteer
FP_DATA = """
PRELOAD = function()
  local t = mock.now()
  local A, M = "Bylund Shamani-?", "Bylund Priest-?"
  _G.ForeverProfiteerDB = { debug = false, ledger = {
    tx = {
      { char = A, type = "loot", amount = 120, t = t - 8300, note = "mixed", n = 2 },
      { char = A, type = "vsale", itemID = 1829, amount = 1563, qty = 1, name = "Short Cutlass", t = t - 9000 },
      { char = A, type = "sale", other = "", ah = "f", refund = 250, amount = 293800, note = "AH cut", qty = 1, name = "Arcanite Bar", t = t - 8900 },
      { char = A, type = "buy", name = "Shiny Fish Scales", amount = 175, ah = "f", t = t - 8800, qty = 20, itemID = 17057 },
      { char = A, type = "mailout", other = "bylund priest", amount = 300, t = t - 8700 },
      { char = A, type = "quest", note = "Prison Break In", amount = 6500, t = t - 8600 },
      { char = A, type = "mailout", other = "Some Guy", amount = 30, t = t - 8500 },
      { char = A, type = "flight", amount = 297, t = t - 8400 },
      { char = A, type = "vsale", qty = 4, name = "Thick Spider's Silk", t = t - 8200 },
      { char = A, type = "expired", amount = 50, name = "Thing", t = t - 8100 },
      { char = M, type = "repair", amount = 700, t = t - 7000 },
      { char = M, type = "flight", amount = 110, t = t + 500 },
    },
    goldLog = {
      [A] = { { t - 9000, 189211 }, { t - 8900, 199120 }, { t - 8000, 288054 } },
      [M] = { { t - 7000, 400000 }, { t + 500, 499000 } },
    },
    chars = { [A] = { class = "SHAMAN", level = 33, faction = "Horde" }, [M] = { class = "PRIEST", level = 40, faction = "Horde" } },
  } }
end
"""
try:
    lua = runtime(preload=FP_DATA)
    ok = bool(lua.execute(read("profiteer.lua"))) and ok
except Exception as e:
    print("LUA ERROR (profiteer):", e)
    ok = False

# ---------------------------------------------------------------- 1f. inventering och priser
INV_APIS = """
PRELOAD = function()
  GAME = { containers = {}, inbox = {}, auctions = {}, prices = {}, queried = 0 }
  _G.C_Container = {
    GetContainerNumSlots = function(bag) return #(GAME.containers[bag] or {}) end,
    GetContainerItemInfo = function(bag, slot) local v = (GAME.containers[bag] or {})[slot]; return v or nil end,
  }
  _G.Enum.TooltipDataType = { Item = 0 }
  _G.TooltipDataProcessor = { AddTooltipPostCall = function(kind, fn) GAME.onItem = fn end }
  _G.Enum.BagIndex = { CharacterBankTab_1 = 6, CharacterBankTab_2 = 7 }
  _G.GetInboxNumItems = function() return #GAME.inbox, #GAME.inbox end   -- two values, as in the game
  _G.GetInboxHeaderInfo = function(i)
    local m = GAME.inbox[i]
    return nil, nil, "Sender", "Subject", 0, m.cod or 0, m.days, #m.items > 0 and #m.items or nil
  end
  _G.GetInboxItem = function(i, a)
    local it = GAME.inbox[i].items[a]
    if it then return "Item " .. it[1], it[1], 1, it[2] end
  end
  _G.C_AuctionHouse = {
    GetNumOwnedAuctions = function() return #GAME.auctions end,
    GetOwnedAuctionInfo = function(i) return GAME.auctions[i] end,
    QueryOwnedAuctions = function() GAME.queried = GAME.queried + 1 end,
  }
  _G.Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function(caller, id) return GAME.prices[id] end } } }
end
"""
try:
    lua = runtime(preload=INV_APIS)
    ok = bool(lua.execute(read("items.lua"))) and ok
except Exception as e:
    print("LUA ERROR (items):", e)
    ok = False

# ---------------------------------------------------------------- 1d2. yrken och recept
try:
    lua = runtime(no_login=True)
    ok = bool(lua.execute(read("recipes.lua"))) and ok
except Exception as e:
    print("LUA ERROR (recipes):", e)
    ok = False

# ---------------------------------------------------------------- 1e. ledgern
LEDGER_APIS = """
PRELOAD = function()
  -- spel-API:erna ledgern hookar och läser; GAME styr svaren
  GAME = { inbox = {}, merchant = {}, bags = {}, ids = {}, sendMoney = 0, stack = 1, tradeGet = 0, tradeGive = 0 }
  local function nothing() end
  _G.GetInboxHeaderInfo = function(i) local m = GAME.inbox[i]; if not m then return end; return nil, nil, m.sender, m.subject, m.money end
  _G.GetInboxInvoiceInfo = function(i)
    local m = GAME.inbox[i]
    if m and m.invoice then return m.invoice, m.itemName, m.buyer, 0, 0, 0, 0, 0, 0, 0, m.count end
  end
  _G.TakeInboxMoney, _G.AutoLootMailItem, _G.SendMail = nothing, nothing, nothing
  _G.GetSendMailMoney = function() return GAME.sendMoney end
  _G.BuyMerchantItem, _G.BuybackItem, _G.RepairAllItems = nothing, nothing, nothing
  _G.GetMerchantItemLink = function(i) return "|Hitem:" .. GAME.merchant[i] .. ":0|h[x]|h" end
  _G.C_MerchantFrame = { GetItemInfo = function() return { stackCount = GAME.stack } end }
  _G.CanMerchantRepair = function() return GAME.canRepair == true end
  _G.C_Container = { UseContainerItem = nothing, GetContainerItemInfo = function(bag, slot) return GAME.bags[bag * 100 + slot] end }
  _G.C_AuctionHouse = { PostItem = nothing, PostCommodity = nothing, PlaceBid = nothing, ConfirmCommoditiesPurchase = nothing,
    GetAuctionInfoByID = function(id) return { itemKey = { itemID = id + 1000 } } end }
  _G.C_Item.GetItemID = function(loc) return loc.id end
  _G.C_Item.GetItemIDForItemInfo = function(name) return GAME.ids[name] end
  _G.AUCTION_OUTBID_MAIL_SUBJECT = "Outbid on %s"
  _G.GetPlayerTradeMoney = function() return GAME.tradeGive end
  _G.GetTargetTradeMoney = function() return GAME.tradeGet end
  local player = _G.UnitName
  _G.UnitName = function(u)
    if u == "player" then return player(u) end
    if GAME.npc then return GAME.npc[1], GAME.npc[2] end
  end
  _G.UnitNameUnmodified = _G.UnitName
end
"""
try:
    lua = runtime(preload=LEDGER_APIS)
    ok = bool(lua.execute(read("ledger.lua"))) and ok
except Exception as e:
    print("LUA ERROR (ledger):", e)
    ok = False

# ---------------------------------------------------------------- 1h. historik
try:
    lua = runtime(preload=LEDGER_APIS)
    ok = bool(lua.execute(read("history.lua"))) and ok
except Exception as e:
    print("LUA ERROR (history):", e)
    ok = False


# ---------------------------------------------------------------- 1d. dubbla konto-id från de gamla addonerna
TWO_IDS = """
PRELOAD = function()
  local t = mock.now()
  local function ch(name, acc, label, extra)
    local r = { name = name, realm = "", class = "MAGE", account = acc, accountLabel = label, updatedAt = t - 100 }
    for k, v in pairs(extra) do r[k] = v end
    return r
  end
  local xp = { level = 10, xp = 1, xpMax = 100, rested = 5, resting = true }
  -- som i spelet 2026-12-10: CraftCooldowns och RestedAlts har var sitt id för samma två konton
  _G.CraftCooldownsDB = { account = { id = "cc0000aa", label = "Main" },
    accounts = { cc0000aa = { label = "Main", lastSeen = t }, cc0000bb = { label = "Second", lastSeen = t }, dead0001 = { label = "konto 1" } },
    trusted = {}, hidden = {},
    chars = { ["Bylund Priest"] = ch("Bylund Priest", "cc0000aa", "Main", { cds = {} }),
              ["Bylund Mage"] = ch("Bylund Mage", "cc0000bb", "Second", { cds = {} }) } }
  _G.RestedAltsDB = { account = { id = "ra0000aa", label = "Main" },
    accounts = { ra0000aa = { label = "Main" }, ra0000bb = { label = "Second" } },
    chars = { ["Bylund Priest"] = ch("Bylund Priest", "ra0000aa", "Main", xp),
              ["Bylund Mage"] = ch("Bylund Mage", "ra0000bb", "Second", xp),
              ["Bylund Alt"] = ch("Bylund Alt", "ra0000bb", "Second", xp),       -- bara i RestedAlts: hittas på kontonamnet
              ["Bylund Own"] = ch("Bylund Own", "ra0000aa", "Main", xp) } }
  -- en sparfil från v0.3.0 som redan tagit in posterna med fel id
  _G.BylundForeverDB = { account = { id = "cc0000aa", label = "Main" }, imported = { identity = "CraftCooldownsDB" },
    accounts = { cc0000aa = { label = "Main" }, ra0000bb = { label = "Second", lastSeen = t - 100 } },
    snap = { char = { ["Bylund Alt"] = { name = "Bylund Alt", account = "ra0000bb", t = t - 100 } },
             rested = { ["Bylund Alt"] = ch("Bylund Alt", "ra0000bb", "Second", { level = 10, xp = 1, xpMax = 100, rested = 5, resting = true, t = t - 100 }) } } }
end
"""
TWO_IDS_TEST = """
section("Two account ids for one account")
local db, Snap = ns.db, ns.Snap
check(db.account.id == "cc0000aa" and db.alias.ra0000aa == "cc0000aa" and db.alias.ra0000bb == "cc0000bb" and db.alias.cc0000bb == nil,
  "the RestedAlts ids are aliases of the CraftCooldowns ids")
local ids = {}
for ds, set in pairs(db.snap) do for key, rec in pairs(set) do if rec.account then ids[rec.account] = true end end end
check(ids.cc0000aa and ids.cc0000bb and not ids.ra0000aa and not ids.ra0000bb, "every record carries the real id")
check(Snap.Get(db, "rested", "Bylund Alt").account == "cc0000bb" and Snap.Get(db, "char", "Bylund Alt").account == "cc0000bb",
  "records saved with the wrong id by v0.3.0 are repaired")
check(db.accounts.ra0000bb == nil and db.accounts.ra0000aa == nil and db.accounts.cc0000bb.label == "Second", "the account list is merged")
run(4)
local chars, accounts = ns.Counts()
check(accounts == 2, "two accounts, not four: " .. accounts)
local line = "S;rested;Bylund Late;" .. (mock.now() + 5) .. ";v1;Bylund Late;;MAGE;Alliance;ra0000bb;Second;" .. (mock.now() + 5) .. ";10;1;100;5;1;;"
ns.Sync.Apply(db, line, mock.now() + 10, {})
check(Snap.Get(db, "rested", "Bylund Late") ~= nil and Snap.Get(db, "rested", "Bylund Late").account == "cc0000bb", "a synced record with an old id is rewritten on arrival")
check(_G.RestedAltsDB.chars["Bylund Mage"].account == "ra0000bb", "the old addon's data is untouched")
io.write(("\\naliases: %d passed, %d failed\\n"):format(PASSED, FAILED))
return FAILED == 0
"""
try:
    lua = runtime(preload=TWO_IDS)
    ok = bool(lua.execute(TWO_IDS_TEST)) and ok
except Exception as e:
    print("LUA ERROR (aliases):", e)
    ok = False

# ---------------------------------------------------------------- 2. synk mellan tre konton
passed = failed = 0


def check(cond, msg):
    global passed, failed
    if cond:
        passed += 1
    else:
        failed += 1
        print("FAIL:", msg)


TEST_DATASETS = """
ns.Store.Register({ name = "t_snap", kind = "snap", fields = { { "gold", "n" } } })
ns.Store.Register({ name = "t_log", kind = "log", keep = 400 * 86400, fields = { { "type", "s" }, { "amount", "n" }, { "who", "s" } } })
"""


class Account:
    def __init__(self, first, surname, cls):
        self.name = first + " " + surname
        self.link = first + "-" + surname          # länkformen, som whisper-mål och avsändare
        # math.random börjar likadant i varje Lua-miljö: olika frön, annars får kontona samma id
        self.lua = runtime(first, surname, cls, preload="math.randomseed(%d)" % (1000 + sum(map(ord, surname))))
        self.lua.execute(TEST_DATASETS)
        self.online = True
        self.got = 0

    def ev(self, code):
        return self.lua.eval(code)

    def ex(self, code):
        return self.lua.execute(code)


def pump(accounts, seconds):
    """Låter tiden gå i alla miljöer och bär meddelandena till rätt mottagare. Returnerar antal levererade."""
    by_link = {a.link: a for a in accounts}
    delivered = 0
    for _ in range(int(seconds / 0.25)):
        for a in accounts:
            a.lua.execute("mock.advance(0.25)")
        for a in accounts:
            if not a.online:
                a.lua.execute("bf.take()")
                continue
            out = a.ev("outbox()")
            if not out:
                continue
            for line in out.split("\x01"):
                target, text = line.split("\x02", 1)
                b = by_link.get(target)
                if b is None or not b.online:
                    # som spelet: systemmeddelandet "No player named ..." (går genom chattfiltret)
                    a.lua.globals().MISSING = target
                    a.ex("for _, f in ipairs(bf.filters) do f.fn(nil, 'CHAT_MSG_SYSTEM', ERR_CHAT_PLAYER_NOT_FOUND_S:format(MISSING)) end")
                    continue
                b.lua.globals().IN_TEXT, b.lua.globals().IN_FROM = text, a.link
                b.ex("deliver(IN_TEXT, IN_FROM)")
                b.got += 1
                delivered += 1
    return delivered


try:
    print("\n== Sync between accounts")
    A = Account("Bylund", "Priest", "PRIEST")
    B = Account("Bylund", "Mage", "MAGE")
    pump([A, B], 10)   # inloggning: ingen känner någon
    check(A.ev("ns.Comm.QueueLength()") == 0 and B.got == 0, "nothing is sent before anyone is trusted")
    check(A.ev("ns.db.account.id") != B.ev("ns.db.account.id"), "each account gets its own id")
    A.ex("ns.SetAccountLabel('Main')")
    B.ex("ns.SetAccountLabel('Second')")

    # A lägger till B; B får en fråga och godkänner
    check(A.ev("ns.Comm.Add('Bylund-Mage')") is True, "A adds B by name (link form accepted)")
    check(A.ev("select(2, ns.Comm.Add('Bylund Priest'))") == A.ev("ns.L.SYNC_SELF"), "adding yourself is refused")
    pump([A, B], 3)
    check(B.ev("ns.db.pending['Bylund Priest'] ~= nil") and B.ev("ns.db.pending['Bylund Priest'].label") == "Main",
          "B gets a pending request with A's account name")
    check(B.ev("ns.Snap.Get(ns.db, 'char', 'Bylund Priest')") is None, "nothing is taken in from an untrusted sender")
    check(B.ev("ns.AccountLabel('%s')" % A.ev("ns.db.account.id")) != "Main", "nor may it name an account")
    B.ex("ns.Comm.Trust('Bylund Priest', 'manual'); ns.Comm.Hello('Bylund Priest')")
    pump([A, B], 15)
    check(A.ev("ns.Snap.Get(ns.db, 'char', 'Bylund Mage').class") == "MAGE"
          and B.ev("ns.Snap.Get(ns.db, 'char', 'Bylund Priest').class") == "PRIEST", "after the handshake both know both characters")
    check(A.ev("ns.AccountLabel(ns.Snap.Get(ns.db, 'char', 'Bylund Mage').account)") == "Second", "account names follow the characters")
    check(A.ev("(ns.Comm.PeerStatus('Bylund Mage'))") == "online" and B.ev("ns.Comm.OnlineCount()") == 1, "both see each other online")
    check(A.ev("ns.Sync.Summary(ns.db, ns.Now())") == B.ev("ns.Sync.Summary(ns.db, ns.Now())"), "summaries are equal")

    # modulernas data följer med i samma synk: rested och cooldowns
    check(B.ev("ns.Snap.Get(ns.db, 'rested', 'Bylund Priest').rested") == 3000 and B.ev("ns.Snap.Get(ns.db, 'rested', 'Bylund Priest').resting") is True,
          "B has A's rested experience after the handshake")
    A.ex("bf.resting = false; bf.rested = 3500; mock.fire('PLAYER_UPDATE_RESTING')")
    A.ex("bf.known[17187] = true; bf.recipeCd[17187] = 80000; mock.fire('TRADE_SKILL_SHOW')")
    pump([A, B], 12)
    check(B.ev("ns.Snap.Get(ns.db, 'rested', 'Bylund Priest').resting") is False and B.ev("ns.Snap.Get(ns.db, 'rested', 'Bylund Priest').rested") == 3500,
          "leaving the inn on A reaches B at once")
    cd = B.ev("(function() local r = ns.Snap.Get(ns.db, 'cd', 'Bylund Priest'); local c = r and r.cds['alch-transmute']; return c and (c.expiresAt - ns.Now()) or -1 end)()")
    check(79900 < cd <= 80000, "a transmute cooldown started on A shows on B with the same end time (%s s left)" % cd)
    check(B.ev("#ns.CD.Store.Entries(ns.CD.db, ns.CD.COOLDOWNS, ns.Now(), {})") == 1, "B's cooldown list has A's transmute")

    # guld: bilden och historiken följer med
    A.ex("bf.money = 1234567; mock.fire('PLAYER_MONEY')")
    pump([A, B], 30)
    check(B.ev("ns.Gold.Of(ns.db, 'Bylund Priest')") == 1234567 and B.ev("#ns.Log.List(ns.db, 'goldlog', 'Bylund Priest')") == 1,
          "A's gold and its first history point reach B")
    check(B.ev("(ns.Gold.Total(ns.db, { account = ns.Snap.Get(ns.db, 'char', 'Bylund Priest').account }))") == 1234567,
          "B can sum A's account")

    # ledgern: en guldändring på A blir en post som B får
    A.ex("bf.money = bf.money + 4321; mock.fire('PLAYER_MONEY')")
    pump([A, B], 30)
    check(B.ev("#ns.Log.List(ns.db, 'ledger', 'Bylund Priest')") == 1 and B.ev("ns.Log.List(ns.db, 'ledger', 'Bylund Priest')[1].copper") == 4321
          and B.ev("ns.Log.List(ns.db, 'ledger', 'Bylund Priest')[1].type") == "OI", "a ledger entry written on A reaches B")
    check(B.ev("ns.Ledger.Totals(ns.Ledger.Rows(ns.db, { scope = { key = 'Bylund Priest' } })).income") == 4321, "B can sum A's income")

    # inventering: A:s bank når B, som värderar den med sina egna priser
    A.ex("ns.Inventory.Save(ns.db, ns.PlayerKey(), 'bank', { [2589] = { n = 3, b = 1 } }, nil, ns.Now())")
    pump([A, B], 40)
    check(B.ev("ns.Snap.Get(ns.db, 'inv_bank', 'Bylund Priest').items[2589].n") == 3
          and B.ev("ns.Snap.Get(ns.db, 'inv_bank', 'Bylund Priest').items[2589].b") == 1, "A's bank reaches B")
    check(B.ev("(ns.Inventory.Value(ns.db, { key = 'Bylund Priest' }))") == 3 * (2589 % 50 + 1), "B values it with its own prices")

    # historik: en post på A når B
    A.ex("ns.History.Add(ns.db, ns.PlayerKey(), { kind = 'de', src = 'Old Sword', srcItem = 25, loot = '10940:2' }, ns.Now())")
    pump([A, B], 30)
    check(B.ev("#ns.History.Rows(ns.db, { kind = 'de' })") == 1 and B.ev("ns.History.Rows(ns.db, { kind = 'de' })[1].e.loot") == "10940:2",
          "a history entry written on A reaches B")

    # levling: en avklarad level på A når B
    A.ex("bf.player.level = bf.player.level + 1; mock.fire('PLAYER_LEVEL_UP', bf.player.level)")
    pump([A, B], 30)
    check(B.ev("#ns.Log.List(ns.db, 'lvl', 'Bylund Priest')") == 1 and B.ev("ns.Leveling.Summary(ns.db, 'Bylund Priest').levels") == 1,
          "a completed level on A reaches B")

    # glömd karaktär: B har en gammal alt som A också känner till; A glömmer den och den försvinner på båda
    B.ex("""
      local t = ns.Now() - 5000
      ns.Snap.Merge(ns.db, 'char', 'Bylund Alt', { name = 'Bylund Alt', class = 'MAGE', account = ns.db.account.id, level = 5, t = t })
      ns.Gold.Record(ns.db, 'Bylund Alt', 5000, t)
      ns.Comm.HelloAll()
    """)
    pump([A, B], 15)
    check(A.ev("ns.Gold.Of(ns.db, 'Bylund Alt')") == 5000 and A.ev("ns.Snap.Get(ns.db, 'char', 'Bylund Alt') ~= nil"), "A learns about B's old alt")
    check(A.ev("ns.Forget.Character('Bylund Alt')") is True, "A forgets it")
    pump([A, B], 15)
    check(A.ev("ns.Snap.Get(ns.db, 'char', 'Bylund Alt')") is None and B.ev("ns.Snap.Get(ns.db, 'char', 'Bylund Alt')") is None
          and B.ev("ns.Gold.Of(ns.db, 'Bylund Alt')") is None and B.ev("#ns.Log.List(ns.db, 'goldlog', 'Bylund Alt')") == 0,
          "the forgotten character is gone on both accounts")
    A.ex("ns.Comm.HelloAll()")
    pump([A, B], 15)
    check(A.ev("ns.Snap.Get(ns.db, 'char', 'Bylund Alt')") is None and A.ev("ns.Sync.Summary(ns.db, ns.Now())") == B.ev("ns.Sync.Summary(ns.db, ns.Now())"),
          "it does not come back with the next sync")

    # hastighetstest: 20 meddelanden, motparten svarar med hur många som kom fram
    A.ex("SPEED = nil; ns.Comm.SpeedTest('Bylund Mage', function(r) SPEED = r end, 20)")
    pump([A, B], 20)
    check(A.ev("SPEED and SPEED.arrived") == 20 and A.ev("SPEED.n") == 20 and A.ev("SPEED.throttled") == 0 and A.ev("SPEED.seconds") >= 4,
          "speed test: 20 sent, 20 arrived")

    # ett nytt hej mellan två konton med samma data kostar bara hälsning + sammanfattning
    pump([A, B], 330)   # låt fördröjda utskick (väskor, pågående level: högst var femte minut) gå klart först
    A.got = B.got = 0
    A.ex("ns.Comm.HelloAll()")
    pump([A, B], 10)
    # sammanfattningen (en rad per dataset, 17 dataset och ett per yrke som har recept) tar två meddelanden åt varje håll
    check(A.got + B.got <= 6, "a hello between accounts in sync is 6 messages at most (was %d)" % (A.got + B.got))

    # A skriver 300 loggposter och en bild medan B är online: de skickas vidare direkt
    A.ex("""
      for i = 1, 300 do
        local e = ns.Log.Append(ns.db, 't_log', 'Bylund Priest', { type = 'loot', amount = i, who = 'Mob ' .. i }, ns.Now())
        ns.Comm.Push(ns.Log.Line('t_log', 'Bylund Priest', e))
      end
      ns.Comm.Push(ns.Snap.Line('t_snap', 'Bylund Priest', ns.Snap.Put(ns.db, 't_snap', 'Bylund Priest', { gold = 12345 }, ns.Now())))
    """)
    B.got = 0
    logs0 = B.ev("ns.Comm.stats.logs")
    pump([A, B], 5)
    check(A.ev("ns.Comm.QueueLength()") > 0, "a big push is queued, not sent at once")
    secs = 5
    while A.ev("ns.Comm.QueueLength()") > 0 and secs < 300:
        pump([A, B], 5)
        secs += 5
    pump([A, B], 3)
    check(B.ev("ns.Log.Count(ns.db, 't_log')") == 300 and B.ev("ns.Snap.Get(ns.db, 't_snap', 'Bylund Priest').gold") == 12345,
          "B has all 300 entries and the snapshot after %d s (%d messages, %.0f bytes per entry)"
          % (secs, B.got, A.ev("#table.concat((function() local t = {} for i, e in ipairs(ns.Log.List(ns.db, 't_log', 'Bylund Priest')) do t[i] = ns.Log.Line('t_log', 'Bylund Priest', e) end return t end)(), '\\n')") / 300))
    print("   300 entries: %d messages, %d s at 4 messages/s" % (B.got, secs))
    check(B.ev("ns.Comm.stats.logs") - logs0 == 300, "B's session numbers count the entries")

    # spelet bromsar: nekade meddelanden provas igen och inget tappas
    A.ex("bf.throttle = 6")
    A.ex("""
      for i = 301, 340 do
        local e = ns.Log.Append(ns.db, 't_log', 'Bylund Priest', { type = 'sale', amount = i }, ns.Now())
        ns.Comm.Push(ns.Log.Line('t_log', 'Bylund Priest', e))
      end
    """)
    pump([A, B], 40)
    check(B.ev("ns.Log.Count(ns.db, 't_log')") == 340 and A.ev("ns.Comm.stats.throttled") == 6, "throttled messages are retried, none lost")

    # strid: kön väntar
    A.ex("bf.combat = true")
    A.ex("local e = ns.Log.Append(ns.db, 't_log', 'Bylund Priest', { type = 'buy', amount = 1 }, ns.Now()); ns.Comm.Push(ns.Log.Line('t_log', 'Bylund Priest', e))")
    pump([A, B], 10)
    check(B.ev("ns.Log.Count(ns.db, 't_log')") == 340 and A.ev("ns.Comm.QueueLength()") > 0, "nothing is sent in combat")
    A.ex("bf.combat = false")
    pump([A, B], 6)
    check(B.ev("ns.Log.Count(ns.db, 't_log')") == 341, "the queue continues after combat")

    # B går offline; A skriver mer; B kommer tillbaka och får bara det nya
    B.online = False
    A.ex("for i = 1, 25 do ns.Log.Append(ns.db, 't_log', 'Bylund Priest', { type = 'quest', amount = i }, ns.Now()) end")
    A.ex("ns.Comm.HelloAll()")
    pump([A, B], 5)
    check(A.ev("(ns.Comm.PeerStatus('Bylund Mage'))") == "offline", "a whisper to an offline character marks it offline")
    check(A.ev("#bf.filters") == 1, "the 'no player named' message goes through the chat filter")
    B.online = True
    B.got = 0
    B.ex("ns.Comm.HelloAll()")
    pump([A, B], 30)
    check(B.ev("ns.Log.Count(ns.db, 't_log')") == 366 and A.ev("(ns.Comm.PeerStatus('Bylund Mage'))") == "online",
          "after coming back B gets the 25 missed entries (%d messages)" % B.got)
    check(B.got < 40, "catching up sends only what was missing")

    # ett tredje konto som bara känner B får A:s data via B, och litar sedan på A
    C = Account("Bylund", "Rogue", "ROGUE")
    C.ex("ns.SetAccountLabel('Third')")
    A.online = False
    B.ex("ns.Comm.Add('Bylund Rogue')")
    pump([B, C], 3)
    C.ex("ns.Comm.Trust('Bylund Mage', 'manual'); ns.Comm.Hello('Bylund Mage')")
    secs = 0
    while (C.ev("ns.Log.Count(ns.db, 't_log')") < 366 or B.ev("ns.Comm.QueueLength()") > 0) and secs < 400:
        pump([B, C], 5)
        secs += 5
    pump([B, C], 5)
    check(C.ev("ns.Log.Count(ns.db, 't_log')") == 366 and C.ev("ns.Snap.Get(ns.db, 't_snap', 'Bylund Priest').gold") == 12345,
          "C gets A's history through B (%d s)" % secs)
    check(C.ev("ns.db.trusted['Bylund Priest']") == "auto" and C.ev("ns.AccountLabel(ns.Snap.Get(ns.db, 'char', 'Bylund Priest').account)") == "Main",
          "C trusts A automatically and knows its account name")
    check(C.ev("ns.Log.List(ns.db, 't_log', 'Bylund Priest')[366].type") == "quest", "the newest entries are the same on C")
    A.online = True
    C.ex("ns.Comm.HelloAll()")
    pump([A, B, C], 5)
    check(A.ev("ns.db.pending['Bylund Rogue'] ~= nil") and A.ev("ns.Snap.Get(ns.db, 'char', 'Bylund Rogue')") is None,
          "A does not know C yet: C's hello is only a request")
    A.ex("ns.Comm.HelloAll()")   # som vid A:s inloggning: B berättar om C
    pump([A, B, C], 15)
    check(A.ev("ns.db.pending['Bylund Rogue']") is None, "the request goes away once C is trusted through B")
    C.ex("ns.Comm.HelloAll()")
    pump([A, B, C], 15)
    check(A.ev("ns.Snap.Get(ns.db, 'char', 'Bylund Rogue') ~= nil") and A.ev("ns.db.trusted['Bylund Rogue']") == "auto",
          "A learns about C when they meet")
    sums = {x.ev("ns.Sync.Summary(ns.db, ns.Now())") for x in (A, B, C)}
    check(len(sums) == 1, "all three accounts end with the same data")

    # synk avstängd: inget tas emot
    B.ex("ns.db.settings.autoSync = false")
    A.ex("local e = ns.Log.Append(ns.db, 't_log', 'Bylund Priest', { type = 'buy', amount = 2 }, ns.Now()); ns.Comm.Push(ns.Log.Line('t_log', 'Bylund Priest', e))")
    pump([A, B, C], 8)
    check(B.ev("ns.Log.Count(ns.db, 't_log')") == 366 and C.ev("ns.Log.Count(ns.db, 't_log')") == 367, "an account with sync off takes nothing in")

    # jämför igen utan ny inloggning: det som inte skickades direkt kommer fram inom tio minuter
    B.ex("ns.db.settings.autoSync = true")
    pump([A, B, C], 700)
    check(len({x.ev("ns.Sync.Summary(ns.db, ns.Now())") for x in (A, B, C)}) == 1, "accounts that stay online compare again and catch up")
    A.ex("ns.Snap.Put(ns.db, 't_snap', 'Bylund Priest', { gold = 777 }, ns.Now())")   # ändring utan Comm.Push
    pump([A, B, C], 30)
    check(B.ev("(ns.Snap.Get(ns.db, 't_snap', 'Bylund Priest') or {}).gold") != 777, "a change that is not pushed stays behind at first")
    pump([A, B, C], 700)
    check(B.ev("(ns.Snap.Get(ns.db, 't_snap', 'Bylund Priest') or {}).gold") == 777 and C.ev("(ns.Snap.Get(ns.db, 't_snap', 'Bylund Priest') or {}).gold") == 777,
          "the next comparison brings it over")
    A.got = B.got = C.got = 0
    pump([A, B, C], 620)
    check(A.got <= 8, "a comparison between accounts in sync costs a few messages (was %d)" % A.got)
    # statusraden säger till när ett konto inte synkat på länge
    check("last synced" not in A.ev("ns.UI:StatusText()") and A.ev("#ns.Comm.Stale(ns.Now())") == 0, "accounts in sync are not called stale")
    C.online = False
    pump([A, B], 4300)
    check(A.ev("#ns.Comm.Stale(ns.Now())") == 1 and "Third last synced" in A.ev("ns.UI:StatusText()"),
          "an account that has been away is named in the status line: " + A.ev("ns.UI:StatusText()"))
    C.online = True
    C.ex("ns.Comm.HelloAll()")
    pump([A, B, C], 30)
    check(A.ev("#ns.Comm.Stale(ns.Now())") == 0, "and not once it is back in sync")

    # fönstret på A: Sync-fliken och statusraden
    A.ex("ns.UI:ShowTab('sync')")
    check(A.ev("#ns.UI.tabs:Page('sync').list.entries") == 2 and A.ev("ns.UI.tabs:Page('sync').list.rows[1].badge:GetText()") == "Online",
          "A's Sync tab lists both other accounts as online")
    check("3 characters on 3 accounts" in A.ev("ns.UI:StatusText()"), "status line counts three accounts: " + A.ev("ns.UI:StatusText()"))
    print("\nsync: %d passed, %d failed" % (passed, failed))
except Exception as e:
    print("ERROR (sync):", e)
    failed += 1

# ---------------------------------------------------------------- 3. Naowh Forever-utseendet
naowh_ok = True
try:
    lua3 = LuaRuntime(unpack_returned_tuples=True)
    g3 = lua3.globals()
    g3.ADDON_DIR = ADDON_DIR.replace("\\", "/")
    g3.ADDON_NAME = os.path.basename(ADDON_DIR)
    g3.MOCK_PATH = os.path.join(HERE, "mock_wow.lua").replace("\\", "/")
    g3.MOCK_BF_PATH = os.path.join(HERE, "mock_bf.lua").replace("\\", "/")
    naowh_ok = bool(lua3.execute(read("run_naowh.lua")))
except Exception as e:
    print("LUA ERROR (naowh):", e)
    naowh_ok = False

sys.exit(0 if ok and failed == 0 and naowh_ok else 1)
