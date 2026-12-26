-- Tester för modulerna Cooldowns och Rested inne i Bylund Forever: import från de gamla addonerna, modulens
-- namnrymd, skanning, radformatet, flikarna, pop-uperna och inställningarna. Körs efter boot.lua med inloggning
-- och en PRELOAD som lägger upp CraftCooldownsDB och RestedAltsDB (run.py).
local Store, Snap, W = ns.Store, ns.Snap, ns.W
local CD, RS = ns.CD, ns.RS
local db = ns.db

section("Import of cooldowns and rested")
local mage = Snap.Get(db, "cd", "Bylund Mage")
check(mage and mage.cds["alch-transmute"].spellID == 17187 and mage.t == mage.updatedAt, "cooldown record imported with its time")
check(Snap.Get(db, "cd", "Old-Realm") == nil and Snap.Get(db, "cd", "Old") == nil, "records in the old realm form are skipped")
local rmage = Snap.Get(db, "rested", "Bylund Mage")
check(rmage and rmage.level == 30 and rmage.rested == 1500 and rmage.resting == true, "rested record imported")
local ch = Snap.Get(db, "char", "Bylund Mage")
check(ch and ch.class == "MAGE" and ch.account == "bbbbbbbb" and ns.AccountLabel("bbbbbbbb") == "Second", "the character itself is known, with its account")
check(db.cd.settings.ahCut == false and db.cd.ui.groupByAccount == true
  and db.rested.settings.warnHours == 12 and db.rested.settings.hideMaxed == false, "pop-up settings came along")
check(db.imported.cd == "CraftCooldownsDB" and db.imported.rested == "RestedAltsDB", "the import is noted")
check(_G.CraftCooldownsDB.chars["Bylund Mage"].t == nil, "the old addon's data is not touched")
db.cd.settings.ahCut = true
ns.Import.Data(db)
check(db.cd.settings.ahCut == true, "settings are only imported once")

section("Module namespace")
check(CD.db.chars == db.snap.cd and RS.db.chars == db.snap.rested, "db.chars is the module's dataset")
check(CD.db.settings == db.cd.settings and RS.db.settings == db.rested.settings and CD.db.hidden == db.hidden
  and CD.db.account == db.account, "own settings, shared identity")
check(CD.db.settings.autoSync == true and RS.db.settings.debug == false, "shared settings fall through")
check(CD.Store ~= Store and CD.Store ~= RS.Store and CD.L ~= RS.L and CD.Alerts ~= RS.Alerts and CD.W == W, "each module has its own Store, texts and alerts")
check(CD.Scanner.PlayerKey() == ns.PlayerKey() and RS.Scanner.PlayerKey() == ns.PlayerKey(), "same character key everywhere")

section("Scanning")
run(4)
local me = ns.PlayerKey()
local r = Snap.Get(db, "rested", me)
check(r and r.level == 42 and r.xp == 2000 and r.rested == 3000 and r.resting == true and r.t <= r.updatedAt and r.account == db.account.id,
  "rested scan at login writes the player's record: " .. tostring(r and (r.level .. " " .. r.xp .. " " .. r.rested .. " " .. tostring(r.resting) .. " " .. r.t .. " " .. r.updatedAt .. " " .. tostring(r.account))))
bf.known[17187] = true; bf.recipeCd[17187] = 3600
mock.fire("TRADE_SKILL_SHOW"); run(3)
local c = Snap.Get(db, "cd", me)
check(c and c.cds["alch-transmute"] and math.abs(c.cds["alch-transmute"].expiresAt - ns.Now() - 3600) < 10 and c.t <= c.updatedAt,
  "cooldown scan writes the player's record")
local t1 = r.t
run(65)
r = Snap.Get(db, "rested", me)
check(r.t == t1 and r.updatedAt > t1, "an unchanged scan moves 'seen' but not the sync time")

-- Bortvalt yrke: cooldownen tas bort först när yrkeslistan säkert saknar det, i två läsningar
do
  local S = CD.Scanner
  local profs = { 171 }   -- skillLine per yrkesplats
  local trans = c.cds["alch-transmute"]
  check(S.Professions() == nil, "without a profession API nothing is known about professions")
  bf.known[17187] = nil
  S.Scan("spell"); run(S.CONFIRM + 5)
  check(Snap.Get(db, "cd", me).cds["alch-transmute"] ~= nil, "an unknown recipe alone does not remove the cooldown")
  _G.GetProfessions = function() return 1 end
  _G.GetProfessionInfo = function(i) return "Prof", 1, 300, 300, 0, 0, profs[i] end
  S.Scan("spell")
  check(Snap.Get(db, "cd", me).cds["alch-transmute"] ~= nil and next(S.missing) == nil, "the profession is still there: the cooldown stays")
  profs[1] = 197
  S.Scan("login"); S.Scan("logout")
  check(next(S.missing) == nil, "login and logout scans never start a removal")
  local before = Snap.Get(db, "cd", me).t
  S.Scan("spell")
  check(Snap.Get(db, "cd", me).cds["alch-transmute"] ~= nil and S.missing["alch-transmute"] ~= nil, "first reading without the profession only notes it")
  _G.GetProfessionInfo = function(i) return "Prof", 1, 300, 300, 0, 0, nil end
  run(S.CONFIRM + 5)
  check(Snap.Get(db, "cd", me).cds["alch-transmute"] ~= nil and next(S.missing) == nil, "a profession without an id: the answer is not trusted")
  _G.GetProfessionInfo = function(i) return "Prof", 1, 300, 300, 0, 0, profs[i] end
  S.Scan("spell"); run(S.CONFIRM + 5)
  local after = Snap.Get(db, "cd", me)
  check(after.cds["alch-transmute"] == nil and after.t > before, "second reading removes it and moves the sync time")
  local peer = { accounts = {}, snap = { cd = { [me] = { t = before, updatedAt = before, name = me, cds = { ["alch-transmute"] = trans } } } } }
  ns.Sync.Apply(peer, Snap.Line("cd", me, after), ns.Now(), {})
  check(Snap.Get(peer, "cd", me).cds["alch-transmute"] == nil, "the removal reaches the other accounts")
  -- tillbaka som det var för resten av testerna
  _G.GetProfessions, _G.GetProfessionInfo = nil, nil
  bf.known[17187] = true; bf.recipeCd[17187] = 3600
  mock.fire("TRADE_SKILL_SHOW"); run(3)
  c = Snap.Get(db, "cd", me)
  check(c.cds["alch-transmute"] ~= nil, "learning it again brings the cooldown back")
end

-- Bortvald Legacy-perk (respec): Dedicated Study försvinner när dess nod har rank 0, även om cooldownen löper kvar
do
  local S = CD.Scanner
  local DS, key = 1225469, "legacy-dedicated-study"
  local oldTraits, oldConst, oldCd = _G.C_Traits, _G.Constants, _G.C_Spell and _G.C_Spell.GetSpellCooldown
  local rank, readable = 1, true
  _G.Constants = setmetatable({ LegacyConsts = { LEGACY_TREE_ADVENTURE_ID = 1188, LEGACY_TREE_PROFESSIONS_ID = 1190 } }, { __index = oldConst })
  _G.C_Traits = {
    GetConfigIDByTreeID = function(tree) if readable then return tree + 1 end end,
    GetTreeNodes = function(tree) return tree == 1190 and { 501, 502 } or { 110301 } end,
    GetNodeInfo = function(config, node) return { activeRank = node == 502 and rank or 0, entryIDs = { node * 10 } } end,
    GetEntryInfo = function(config, entry) return { definitionID = entry + 1 } end,
    GetDefinitionInfo = function(d) return { spellID = d == 5021 and DS or 1 } end,
  }
  _G.C_Spell = _G.C_Spell or {}
  _G.C_Spell.GetSpellCooldown = function(id) if id == DS then return { startTime = GetTime(), duration = 82800 } end return { startTime = 0, duration = 0 } end
  bf.known[DS] = true
  S.Scan("spell")
  check(S.LegacyRank(DS) == 1 and S.legacyNode[DS].node == 502 and Snap.Get(db, "cd", me).cds[key] ~= nil, "the perk's node is found and its cooldown tracked")
  bf.known[DS], rank = nil, 0   -- respec: perken borta, cooldownen löper kvar
  S.Scan("login")
  check(Snap.Get(db, "cd", me).cds[key] ~= nil and S.missing[key] == nil, "a login scan never removes it")
  readable = false
  S.Scan("spell"); run(S.CONFIRM + 5)
  check(Snap.Get(db, "cd", me).cds[key] ~= nil, "Legacy data that can't be read: the cooldown stays")
  readable = true
  S.Scan("spell")
  check(Snap.Get(db, "cd", me).cds[key] ~= nil and S.missing[key] ~= nil, "first reading with rank 0 only notes it")
  run(S.CONFIRM + 5)
  check(Snap.Get(db, "cd", me).cds[key] == nil, "second reading removes Dedicated Study, although its cooldown is still running")
  rank = 1; bf.known[DS] = true
  S.Scan("spell")
  check(Snap.Get(db, "cd", me).cds[key] ~= nil, "picking the perk again brings it back")
  -- noden hittas inte: spellen okänd + läsbara träd räcker
  S.legacyNode = {}
  _G.C_Traits.GetDefinitionInfo = function() return { spellID = 1 } end
  bf.known[DS] = nil
  _G.C_Spell.GetSpellCooldown = function() return { startTime = 0, duration = 0 } end
  S.Scan("spell"); run(S.CONFIRM + 5)
  check(S.LegacyRank(DS) == nil and Snap.Get(db, "cd", me).cds[key] == nil, "without the node: an unknown spell with readable Legacy trees is enough")
  _G.C_Traits, _G.Constants, _G.C_Spell.GetSpellCooldown = oldTraits, oldConst, oldCd
  S.legacyNode, S.missing = {}, {}
  c = Snap.Get(db, "cd", me)
end

-- Ett tillfälligt "0 kvar" från spelet (strax efter inloggning) får inte göra en löpande cooldown klar
do
  local S = CD.Scanner
  local key = "item-salt-shaker"
  local oldItem, oldCont = _G.C_Item, _G.C_Container
  local start, dur = GetTime(), 255600
  _G.C_Item = setmetatable({ GetItemCount = function(id) return id == 15846 and 1 or 0 end }, { __index = oldItem })
  _G.C_Container = setmetatable({ GetItemCooldown = function() return start, dur, 1 end }, { __index = oldCont })
  S.Scan("spell")
  local exp = Snap.Get(db, "cd", me).cds[key].expiresAt
  check(exp > ns.Now() + 250000, "Salt Shaker in the bags is tracked with its real time")
  local s0 = start
  start, dur = 0, 0   -- spelet svarar 0 en stund
  S.Scan("login"); S.Scan("spell")
  check(Snap.Get(db, "cd", me).cds[key].expiresAt == exp and S.zero[key] ~= nil, "a first '0 left' against a running cooldown is not believed")
  start, dur = s0, 255600
  run(S.ZERO_CONFIRM + 5)
  check(Snap.Get(db, "cd", me).cds[key].expiresAt > ns.Now() and S.zero[key] == nil, "the real time coming back clears the doubt")
  start, dur = 0, 0
  S.Scan("spell"); S.Scan("logout")
  check(Snap.Get(db, "cd", me).cds[key].expiresAt > ns.Now(), "a logout scan never zeroes it")
  S.zero[key] = ns.Now() - S.ZERO_CONFIRM   -- utan run(): pop-up-testerna längre ner ska inte se en klar Salt Shaker
  S.Scan("spell")
  check(Snap.Get(db, "cd", me).cds[key].expiresAt == 0, "a '0 left' that holds for half a minute is accepted")
  -- bortvalt yrke med Salt Shaker kvar i väskan: den försvinner, och kommer inte tillbaka
  local line = 165
  local function has() return Snap.Get(db, "cd", me).cds[key] ~= nil end
  _G.GetProfessions = function() return 1 end
  _G.GetProfessionInfo = function() return "Prof", 1, 300, 300, 0, 0, line end
  start, dur = GetTime(), 255600
  S.Scan("spell"); run(S.CONFIRM + 5)
  check(has() and S.missing[key] == nil, "a leatherworker keeps the Salt Shaker")
  line = 197
  S.Scan("login"); S.Scan("spell")
  check(has() and S.missing[key] ~= nil, "Leatherworking gone: the first reading only notes it")
  run(S.CONFIRM + 5)
  check(not has(), "the second reading removes the Salt Shaker, although it is still in the bags")
  S.Scan("login"); S.Scan("spell"); run(S.CONFIRM + 5)
  check(not has(), "and it does not come back")
  line = nil
  S.Scan("spell")
  check(not has(), "nor when the game's answer can't be trusted")
  line = 165
  S.Scan("spell")
  check(has(), "learning Leatherworking again brings it back")
  _G.GetProfessions, _G.GetProfessionInfo = nil, nil
  _G.C_Item, _G.C_Container = oldItem, oldCont
  local rec = Snap.Get(db, "cd", me)
  rec.cds[key] = nil
  S.zero = {}
  c = rec
end

section("Wire format")
local line = Snap.Line("cd", me, c)
local ds, key, back = Snap.Parse(line)
check(ds == "cd" and key == me and back.cds["alch-transmute"].expiresAt == c.cds["alch-transmute"].expiresAt and back.t == c.t
  and back.account == db.account.id and not line:find("\n"), "cooldown record round trip: " .. line)
ds, key, back = Snap.Parse(Snap.Line("rested", me, r))
check(ds == "rested" and back.level == 42 and back.rested == 3000 and back.resting == true and back.t == r.t and back.updatedAt == r.updatedAt,
  "rested record round trip")
check(Snap.Parse("S;cd;X;5;garbage") == nil and Snap.Parse("S;rested;X;5;v1;a;b") == nil, "broken payloads are refused")
local other = { accounts = {} }
local n = ns.Sync.Apply(other, line .. "\n" .. Snap.Line("rested", "Bylund Mage", rmage), ns.Now(), {})
check(Snap.Get(other, "cd", me).cds["alch-transmute"] ~= nil and Snap.Get(other, "rested", "Bylund Mage").updatedAt == rmage.updatedAt
  and other.accounts.bbbbbbbb.label == "Second", "applied on another account, account name included")
check(#ns.Sync.Digest(db, { "cd", "rested" }, ns.Now()) > 0 and ns.Sync.Summary(db, ns.Now()):find("cd", 1, true) ~= nil, "both datasets are in the sync summary")

section("Pop-ups")
local Away = ns.Away
do
  local kinds = {}
  for _, r in ipairs(Away.model.rows) do kinds[#kinds + 1] = r.src.key .. ":" .. (r.e.char and r.e.char.name or r.e.key) end
  check(Away:IsShown() and table.concat(kinds, ",") == "cd:Bylund Mage,rested:Bylund Mage", "one pop-up at login with the ready transmute and the full rested: " .. table.concat(kinds, ","))
  check(Away.frame.title:GetText() == "While you were away" and Away.frame.intro:GetText():find("fully rested", 1, true), "title and summary: " .. tostring(Away.frame.intro:GetText()))
end
Away.frame:Hide()
run(40)
check(not Away:IsShown(), "a closed pop-up stays closed")
do   -- rested-pop-upen: stängd och uppskjuten gäller över nya läsningar och inloggningar
  local A = RS.Alerts
  check(db.rested.popupSeen["Bylund Mage"] == "F", "a closed rested pop-up is remembered as 'full', without the record's time")
  rmage.updatedAt = rmage.updatedAt + 30   -- ny bild av samma karaktär (inloggad på ett annat konto)
  run(35)
  check(not Away:IsShown(), "a new reading of the same full character does not bring it back")
  Away.Popup(false, true)
  check(db.rested.popupSeen["Bylund Mage"] == "F" and not Away:IsShown(), "nor does logging in on another character")
  local oldKey = RS.Scanner.PlayerKey
  RS.Scanner.PlayerKey = function() return "Bylund Mage" end   -- inloggad på magen själv
  Away.Popup(false)
  RS.Scanner.PlayerKey = oldKey
  check(db.rested.popupSeen["Bylund Mage"] == "F" and not Away:IsShown(), "being logged in on the character itself does not forget it")
  A.Prune(db.rested, {})
  check(db.rested.popupSeen["Bylund Mage"] == nil, "a character no longer near the cap is forgotten, so it shows again next time")
  Away.Popup(true)
  Away:Snooze(60); run(35)
  check(db.away.snooze ~= nil and db.away.minutes == 60 and not Away:IsShown() and db.rested.popupSeen["Bylund Mage"] == nil, "'Remind me' hides it without marking anything as seen")
  Away.Popup(false, true)
  check(not Away:IsShown(), "and holds over a login")
  db.away.snooze = ns.Now() - 1
  run(35)
  check(Away:IsShown(), "and then the pop-up comes back")
  Away.frame:Hide()
  -- cooldown-pop-upen: samma sak
  local id = "Bylund Mage|alch-transmute"
  local mage = Snap.Get(db, "cd", "Bylund Mage")
  local seenAt = db.cd.popupSeen[id]
  check(seenAt ~= nil, "a closed cooldown pop-up is remembered per cooldown")
  Away.Popup(false, true); run(35)
  check(db.cd.popupSeen[id] == seenAt and not Away:IsShown(), "logging in on another character does not bring the cooldown pop-up back")
  local oldScope = db.cd.settings.popupScope
  db.cd.settings.popupScope = "character"; run(35)
  check(db.cd.popupSeen[id] == seenAt, "a narrower pop-up scope does not forget other characters' cooldowns")
  db.cd.settings.popupScope = oldScope
  local ready = mage.cds["alch-transmute"].expiresAt
  mage.cds["alch-transmute"].expiresAt = ns.Now() + 500   -- använd: på cooldown igen
  run(35)
  check(db.cd.popupSeen[id] == nil and not Away:IsShown(), "a used cooldown is forgotten")
  mage.cds["alch-transmute"].expiresAt = ns.Now() - 1
  run(35)
  check(Away:IsShown(), "and shows again the next time it is ready")
  Away.frame:Hide()
  mage.cds["alch-transmute"].expiresAt = ready
  db.cd.popupSeen[id] = ready
  -- den inloggades egen: spelet säger "0 kvar" om en cooldown som redan är klar -> tiden den blev klar står kvar
  do
    local S = CD.Scanner
    local rec = Snap.Get(db, "cd", me)
    local old = rec.cds["alch-transmute"]
    local t0 = ns.Now() - 100
    rec.cds["alch-transmute"] = { expiresAt = t0, spellID = 17187 }
    local oldCd = _G.C_Spell and _G.C_Spell.GetSpellCooldown
    _G.C_Spell = _G.C_Spell or {}
    _G.C_Spell.GetSpellCooldown = function() return { startTime = 0, duration = 0 } end
    local was = S.tradeskillOpen
    S.tradeskillOpen = false
    S.Scan("spell")
    check(Snap.Get(db, "cd", me).cds["alch-transmute"].expiresAt == t0, "a ready cooldown keeps the time it became ready when the game answers 0")
    S.tradeskillOpen = was
    _G.C_Spell.GetSpellCooldown = oldCd
    rec.cds["alch-transmute"] = old
  end
  -- brev som snart går ut: samma fönster
  db.snap.inv_mail = db.snap.inv_mail or {}
  local oldMail = db.snap.inv_mail["Bylund Mage"]
  db.snap.inv_mail["Bylund Mage"] = { items = { [2589] = { n = 3, b = 0 } }, exp = ns.Now() + 86400, t = ns.Now() }
  run(35)
  check(Away:IsShown() and Away.model.rows[1].src.key == "mail" and Away.model.fresh == 1 and Away.frame.title:GetText() == "Ready now", "expiring mail opens it, listed first")
  mock.click(Away.frame.list.rows[1])
  check(not Away:IsShown() and ns.UI.tabs:Current() == "items" and db.itemsUI.loc == "mail" and db.away.seen["Bylund Mage"] ~= nil, "a click on it opens Items with the mail, and it is seen")
  run(35)
  check(not Away:IsShown(), "seen mail does not bring it back")
  db.away.seen = {}; db.settings.mailPopup = false; run(35)
  check(not Away:IsShown(), "mail can be left out")
  db.settings.mailPopup = true; db.itemsUI.loc = "all"
  db.snap.inv_mail["Bylund Mage"] = oldMail
  -- i strid väntar den
  local oldCombat = _G.InCombatLockdown
  _G.InCombatLockdown = function() return true end
  db.cd.popupSeen = {}; run(35)
  check(not Away:IsShown() and Away.waitCombat, "never in combat")
  _G.InCombatLockdown = oldCombat
  ns:Fire("CombatEnd")
  check(Away:IsShown(), "it opens when the fight is over")
  Away.frame:Hide()
end
mock.loadedAddons.CraftCooldowns = true
db.cd.popupSeen = {}
run(35)
check(CD.OldLoaded() and not RS.OldLoaded() and not Away:IsShown(), "no cooldown pop-up while CraftCooldowns itself is enabled")
mock.loadedAddons.CraftCooldowns = nil
run(35)
check(Away:IsShown(), "it comes back once CraftCooldowns is off")
Away.frame:Hide()

section("Tabs and settings")
ns.UI:ShowTab("cooldowns")
local cp = ns.UI.tabs:Page("cooldowns")
do
  local function ent(name, ready, remaining, profit, perDay, extra)
    local e = { ready = ready, remaining = remaining, char = { name = name }, def = { name = "CD " .. name },
      profit = profit and { best = { profit = profit, perDay = perDay, name = "Recipe " .. name } } or nil }
    for k, v in pairs(extra or {}) do e[k] = v end
    return e
  end
  local s = ns.CD.UI_List.Summary({
    ent("A", true, 0, 1000, 500), ent("B", false, 7200, 3000, 1500), ent("C", false, 600, -200, -100),
    ent("D", true, 0, nil), ent("E", false, math.huge, 400, 400, { unknown = true }),
    ent("F", true, 0, 900, 900, { profit = { skillUp = true, best = { profit = 900, perDay = 900 } } }),
  })
  check(s.total == 6 and s.ready == 3 and s.readyProfit == 1000 and s.priced == 4, "cooldown summary: ready and the profit in them")
  check(s.perDay == 2400 and s.best.char.name == "B" and s.next.char.name == "C", "cooldown summary: gold per day without the losing one, best, next: " .. s.perDay)
  local empty = ns.CD.UI_List.Summary({})
  check(empty.total == 0 and empty.perDay == 0 and empty.next == nil and empty.best == nil, "cooldown summary of nothing")
end
check(cp.cards and cp.cards.ready.value:GetText():find(" of 3", 1, true) and cp.summary.total == 3 and cp.cards.next.value:GetText() ~= nil,
  "summary cards on the Cooldowns tab: " .. tostring(cp.cards and cp.cards.ready.value:GetText()))
do
  local def = { spells = { { 1, "Long", 1000 }, { 2, "Short", 100 } } }
  local P = ns.CD.UI_List.Progress
  check(P({ def = def, cd = { spellID = 2 }, remaining = 25 }) == 0.75 and P({ def = def, cd = {}, remaining = 250 }) == 0.75
    and P({ def = def, cd = {}, ready = true, remaining = 0 }) == 1 and P({ def = def, cd = {}, unknown = true, remaining = math.huge }) == nil, "how far a cooldown has come")
  check(cp.table.rows[1].meter and cp.table.rows[1].title:GetText():find("Bylund", 1, true), "rows like Everyone, with a bar")
end
ns.CD.db.settings.readyOnly = true
cp.Refresh()
check(cp.summary.total == 3 and #cp.table.last.entries == cp.summary.ready, "Ready only filters the list, not the cards")
ns.CD.db.settings.readyOnly = false
cp.Refresh()
do
  -- prishistorik (PriceLog): inspelning, serier, synkrad och diagrammet på fliken
  local PL, Log = ns.CD.PriceLog, ns.Log
  local m = PL.Unpack(PL.Pack({ [17187] = { sell = 100000, cost = 50000 }, [18560] = { sell = 7, cost = 0 } }))
  check(m[17187].sell == 100000 and m[17187].cost == 50000 and m[18560].sell == 7 and PL.Pack(m) == "17187.100000.50000/18560.7.0",
    "price point round trip: " .. PL.Pack(m))
  local oldAuc = _G.Auctionator
  local prices = { [12360] = 100000, [12359] = 30000, [12363] = 20000, [7076] = 1000, [7078] = 2000, [7080] = 3000, [7082] = 6000, [14342] = 500000 }
  local age = 0
  _G.Auctionator = { API = { v1 = {
    GetAuctionPriceByItemID = function(_, id) return prices[id] end,
    GetAuctionAgeByItemID = function(_, id) return prices[id] and age or nil end,
  } } }
  local snap, minAge = PL.Snapshot()
  check(snap[17187] and snap[17187].sell == 100000 and snap[17187].cost == 50000 and snap[1225469].sell == 9000 and snap[1225469].cost == 0
    and snap[18560] == nil and snap[17560].sell == 1000 and snap[17560].cost == 2000 and minAge == 0,
    "today's prices: full recipes only, before the AH cut")
  local d, t0 = {}, 1800000000
  local e1 = PL.Record(d, "A One", snap, 0, t0)
  local _, why1 = PL.Record(d, "A One", snap, 0, t0 + 60)
  local _, why2 = PL.Record(d, "A One", snap, 0, t0 + 7000)
  check(e1 and e1.s == 1 and e1.t == t0 and why1 == "recent" and why2 == "same", "one point, then nothing while prices stand still: " .. tostring(why1) .. " " .. tostring(why2))
  local eB = PL.Record(d, "B Two", snap, 0, t0 + 3000)
  check(eB and eB.s == 1 and #PL.Raw(d) == 2 and #PL.Timeline(d) == 1, "another account's first point says nothing new and is not counted")
  prices[12360] = 120000
  local _, why3 = PL.Record(d, "B Two", PL.Snapshot(), 2, t0 + 7200)
  local e2 = PL.Record(d, "B Two", PL.Snapshot(), 0, t0 + 7200)
  check(why3 == "stale" and e2 and e2.s == 2 and #PL.Timeline(d) == 2, "a new price is a new point, but not from an account that has not scanned today")
  local _, why4 = PL.Record(d, "A One", {}, nil, t0 + 90000)
  local e3 = PL.Record(d, "A One", PL.Snapshot(), nil, t0 + 7200 + 86400)
  local _, why5 = PL.Record(d, "A One", PL.Snapshot(), nil, t0 + 7200 + 86400 + 7200)
  check(why4 == "no prices" and e3 and e3.s == 2 and why5 == "same", "an account compares with its own last point, not with the other account's")
  ns.CD.db.settings.ahCut = true
  local now = t0 + 10 * 86400
  local rs = PL.RecipeSeries(d, 17187, t0 - 86400, now)
  check(#rs.profit == 4 and rs.profit[1][1] == t0 and rs.profit[1][2] == 45000 and rs.profit[2][2] == 64000 and rs.profit[4][1] == now
    and rs.profit[4][2] == 64000 and rs.sell[1][2] == 95000 and rs.cost[2][2] == 50000,
    "recipe series: profit after the cut, drawn up to now: " .. #rs.profit .. " " .. tostring(rs.profit[1] and rs.profit[1][2]))
  local late = PL.RecipeSeries(d, 17187, t0 + 5 * 86400, now)
  check(#late.profit == 2 and late.profit[1][1] == t0 + 5 * 86400 and late.profit[1][2] == 64000, "a period that starts later begins at the value that held then")
  -- två karaktärer med Arcanite (47 h: en gång per 1,96 dagar), en med alla elementar-transmutes (bästa räknas), en förlust
  local groups = { { { 17187, 169200 } }, { { 17187, 169200 } }, { { 17560, 82800 }, { 17561, 82800 } }, { { 99, 86400 } } }
  local ts = PL.TotalSeries(d, groups, t0 - 86400, now)
  local arc1, arc2 = ns.CD.Prices.PerDay(45000, 169200), ns.CD.Prices.PerDay(64000, 169200)
  local e2w = math.floor(3000 * 0.95) - 1000   -- Earth to Water: vatten 3000 - jord 1000; Fire to Earth går med förlust
  check(#ts == 4 and ts[1][2] == 2 * arc1 + e2w and ts[2][2] == 2 * arc2 + e2w and ts[4][1] == now,
    "gold per day over time: best recipe per cooldown, losses left out: " .. tostring(ts[1] and ts[1][2]))
  check(#PL.TotalSeries(d, {}, t0, now) == 0 and #PL.RecipeSeries(d, 4711, t0, now).profit == 0 and PL.PeriodStart(d, "all", now) == t0
    and PL.PeriodStart(d, "7d", now) == now - 7 * 86400, "nothing to draw without cooldowns; periods")
  -- tre konton med olika gamla prislistor: bara ändringar räknas, upprepade gamla priser ger inga spikar
  do
    local function pt(dd, key, t, sell) Log.Append(dd, "cdprice", key, { data = PL.Pack({ [17187] = { sell = sell, cost = 50000 } }) }, t) end
    local dd, u = {}, 1800000000
    pt(dd, "Fresh", u, 250000)            -- konto 1 skannar
    pt(dd, "Bank", u + 3600, 333000)      -- konto 2 loggar in med en gammal prislista
    pt(dd, "Fresh", u + 7200, 250000)     -- konto 1 skriver tillbaka samma pris
    pt(dd, "Bank", u + 10800, 333000)     -- och konto 2 igen
    pt(dd, "Other", u + 14400, 240000)    -- konto 3:s första punkt (kan vara gammal)
    pt(dd, "Fresh", u + 18000, 260000)    -- en riktig ändring
    pt(dd, "Bank", u + 21600, 333000)
    pt(dd, "Other", u + 25200, 255000)    -- konto 3 har skannat om: en ändring
    pt(dd, "Fresh", u + 28800, 260000)    -- konto 1 upprepar sitt, äldre än konto 3:s
    local tl = PL.Timeline(dd)
    check(#PL.Raw(dd) == 9 and #tl == 3 and tl[1].map[17187].sell == 250000 and tl[2].map[17187].sell == 260000 and tl[3].map[17187].sell == 255000,
      "accounts with old price lists: only changes count, so no spikes: " .. #tl)
    local state = PL.State(tl)
    check(state[17187].sell == 255000, "the latest change wins")
  end
  -- säljpris och material bedöms var för sig: ett gammalt säljpris blir inte nytt för att materialen ändras
  do
    local function pt(dd, key, t, sell, cost) Log.Append(dd, "cdprice", key, { data = PL.Pack({ [18560] = { sell = sell, cost = cost } }) }, t) end
    local dd, u = {}, 1800000000
    pt(dd, "Fresh", u, 440000, 8000)
    pt(dd, "Bank", u + 3600, 588590, 9000)    -- gammal prislista
    pt(dd, "Bank", u + 7200, 588590, 10000)   -- bara materialen skannade om
    pt(dd, "Fresh", u + 10800, 420000, 8000)  -- bara säljpriset ändrat
    local tl = PL.Timeline(dd)
    local a, b = tl[2] and tl[2].map[18560], tl[3] and tl[3].map[18560]
    check(#tl == 3 and a.sell == 440000 and a.cost == 10000 and b.sell == 420000 and b.cost == 10000,
      "a stale sale price is not new because the materials changed: " .. (a and (a.sell .. "/" .. a.cost) or "-"))
  end
  -- ett recept med ett gammalt pris tas inte med, fast andra varor är skannade i dag
  do
    local oldAge = _G.Auctionator.API.v1.GetAuctionAgeByItemID
    _G.Auctionator.API.v1.GetAuctionAgeByItemID = function(_, id) return prices[id] and (id == 12360 and 5 or 0) or nil end
    local sn, mn = PL.Snapshot()
    check(sn[17187] == nil and sn[17560] ~= nil and mn == 0, "a recipe with a price from another day is left out of the point")
    _G.Auctionator.API.v1.GetAuctionAgeByItemID = oldAge
  end
  local ds, key, back = Log.Parse(Log.Line("cdprice", "A One", e1))
  local other = {}
  check(ds == "cdprice" and key == "A One" and back.data == e1.data and Log.Insert(other, "cdprice", key, back, t0 + 100)
    and PL.Timeline(other)[1].map[17187].sell == 100000, "price points travel to the other accounts: " .. Log.Line("cdprice", "A One", e1))
  -- i spelet: en punkt sparas, fliken ritar den
  check(cp.chart and cp.chart:IsShown() and #cp.series == 1 and #cp.series[1].points == 0, "the graph is on the tab, empty before any point")
  local saved = PL.Check("test")
  local _, again = PL.Check("test")
  check(saved and again == "recent" and #Log.List(db, "cdprice", ns.PlayerKey()) == 1, "a scan of the auction house saves a point for this account")
  cp.Refresh()
  check(#cp.series == 1 and #cp.series[1].points >= 1 and cp.series[1].points[1][2] > 0 and cp.chartTitle:GetText() == ns.CD.L.CHART_TOTAL,
    "the graph shows gold per day from all cooldowns: " .. tostring(cp.series[1].points[1] and cp.series[1].points[1][2]))
  local first = cp.table.last.entries[1]
  cp.table.onClick(first, "LeftButton")
  check(cp.selected and #cp.series == 3 and cp.chartTitle:GetText():find(cp.selected.name, 1, true), "click a row: its recipe's profit, price and materials")
  cp.table.onClick(first, "LeftButton")
  check(cp.selected == nil and #cp.series == 1, "click it again: back to all cooldowns")
  ns.CD.db.ui.chart.period = "7d"; ns.CD.db.ui.chart.show = false
  cp.Refresh()
  check(not cp.chart:IsShown(), "the graph can be switched off")
  ns.CD.db.ui.chart.show = true
  _G.Auctionator = oldAuc
  cp.Refresh()
end
SlashCmdList.BYLUNDFOREVER("")
check(SLASH_BYLUNDFOREVER1 == "/bylund" and not ns.UI.frame:IsShown(), "/bylund toggles the window")
SlashCmdList.BYLUNDFOREVER("")
ns.UI:ShowTab("cooldowns")
check(ns.UI.tabs:Current() == "cooldowns" and cp.table and #cp.table.last.entries == 3, "cooldowns tab lists three cooldowns: " .. tostring(cp.table and #cp.table.last.entries))
ns.UI:ShowTab("rested")
local rp = ns.UI.tabs:Page("rested")
check(ns.UI.tabs:Current() == "rested" and #rp.table.last.entries == 2, "rested tab lists both characters")
do
  local byKey = {}
  for i, e in ipairs(rp.table.last.entries) do byKey[e.key] = rp.table.rows[i] end
  local mage = byKey["Bylund Mage"]
  check(mage.title:GetText():find("Bylund Mage", 1, true) and mage.meter.bar.value == 1 and mage.meter.right:GetText():find("of 1", 1, true),
    "a full character has a full bar: " .. tostring(mage.meter.left:GetText()) .. " " .. tostring(mage.meter.right:GetText()))
  check(rp.summary:GetText():find("fully rested", 1, true), "summary: " .. tostring(rp.summary:GetText()))
  ns.db.rested.ui.sort.key, ns.db.rested.ui.sort.desc = "wr", true   -- en kolumn som togs bort i v0.14.2
  rp.Refresh()
  check(ns.db.rested.ui.sort.key == "left" and ns.db.rested.ui.sort.desc == false, "a saved sort on a removed column falls back")
  mock.click(mage, "RightButton")
  check(W.IsPopupShown(), "a right-click opens the character's menu")
  W.ClosePopup()
  check(ns.RS.UI_List.Clock(ns.Now() + 20 * 86400) == date("%d %b", ns.Now() + 20 * 86400) and ns.RS.UI_List.Clock(ns.Now() + 3600):find(":", 1, true), "far away: a date, not a weekday")
end
ns.UI:ShowTab("reminders")
local st = ns.UI.tabs:Page("reminders")
mock.click(st.modules.CD.checks.popup)
mock.click(st.modules.RS.checks.alerts)
check(db.cd.settings.popup == false and db.rested.settings.popup == true and db.rested.settings.alerts == false and db.cd.settings.alerts == true,
  "each module's checkboxes change its own settings")
mock.click(st.test)
check(Away:IsShown() and #Away.model.lists == 1 and Away.model.lists[1].src.key == "rested", "Show it now opens the pop-up with what is ticked")
Away.frame:Hide()
check(SlashCmdList.BYLUNDFOREVERCD ~= nil and SlashCmdList.BYLUNDFOREVERRS ~= nil, "/cc and /rested are registered")
SlashCmdList.BYLUNDFOREVERCD("")
check(ns.UI.tabs:Current() == "cooldowns", "/cc opens the Cooldowns tab")

section("Turning tabs off")
do
  local sp = ns.UI.tabs:Page("settings") or (ns.UI:ShowTab("settings") or ns.UI.tabs:Page("settings"))
  ns.UI:ShowTab("settings")
  sp = ns.UI.tabs:Page("settings")
  check(sp.tabs.ledger and sp.tabs.cooldowns and not sp.tabs.overview and not sp.tabs.home and not sp.tabs.sync and not sp.tabs.settings,
    "every page but Home, Summary, Accounts and General can be turned off")
  mock.click(sp.tabs.cooldowns)
  check(db.tabsOff.cooldowns == true and not ns.UI.TabOn("cooldowns") and ns.UI.TabOn("rested"), "unticking a tab saves the choice")
  local shown = false
  local old = CD.Alerts.Check
  CD.Alerts.Check = function() shown = true end
  ns:Fire("Tick")
  check(shown == false, "a hidden Cooldowns tab gives no notices or pop-up")
  -- fönstret byggt på nytt (som efter en omladdning): fliken finns inte
  local frame, tabs = ns.UI.frame, ns.UI.tabs
  ns.UI.frame, ns.UI.tabs = nil, nil
  local okBuild = pcall(function() ns.UI:Build() end)
  local has = false
  if okBuild then for _, k in ipairs(ns.UI.tabs.order) do if k == "cooldowns" then has = true end end end
  check(okBuild and not has and #ns.UI.tabs.order == #tabs.order - 1, "after a reload the tab is gone")
  ns.UI.frame, ns.UI.tabs = frame, tabs
  mock.click(sp.tabs.cooldowns)
  ns:Fire("Tick")
  check(db.tabsOff.cooldowns == nil and shown == true, "ticking it again brings the notices back")
  CD.Alerts.Check = old
end

section("Delete all data")
ns.UI:ShowTab("data")
st = ns.UI.tabs:Page("data")
check(st.buttons.import:IsShown() and not st.buttons.importFP:IsShown(), "only the import there is something for")
mock.click(st.buttons.resetAll); mock.acceptPopup()
check(Snap.Get(ns.db, "cd", "Bylund Mage") == nil and Snap.Get(ns.db, "rested", "Bylund Mage") == nil, "old data is not re-imported by itself")
check(Snap.Get(ns.db, "rested", me) ~= nil and CD.db.chars == ns.db.snap.cd, "the player is scanned again into the new data")
mock.click(st.buttons.import)
check(Snap.Get(ns.db, "cd", "Bylund Mage") ~= nil and Snap.Get(ns.db, "rested", "Bylund Mage") ~= nil and ns.db.cd.settings.ahCut == false,
  "the import button brings cooldowns, rested and settings back")

io.write(("\nmodules: %d passed, %d failed\n"):format(PASSED, FAILED))
return FAILED == 0
