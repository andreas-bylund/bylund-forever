-- Enhetstester för Store, Snap, Log, Sync, Import, Core och fönstret. Körs efter boot.lua (med NO_LOGIN och
-- PRELOAD som lägger upp en gammal CraftCooldownsDB).
local Store, Snap, Log, Sync, W, L = ns.Store, ns.Snap, ns.Log, ns.Sync, ns.W, ns.L

-- två testdataset: en bild och en logg med 10 dygns gräns
Store.Register({ name = "t_snap", kind = "snap", fields = { { "gold", "n" }, { "note", "s" }, { "resting", "b" } } })
Store.Register({ name = "t_log", kind = "log", keep = 10 * 86400, fields = { { "type", "s" }, { "amount", "n" }, { "who", "s" } } })
local T0 = 1760000000

section("Store.Base")
check(Store.CharKey("Bylund Priest") == "Bylund Priest", "key = full name")
check(Store.FullName("Bylund", "Priest") == "Bylund Priest" and Store.FullName("Bylund", "") == "Bylund"
  and Store.FullName("Bylund Priest", "Priest") == "Bylund Priest" and Store.FullName(nil, "x") == nil, "first name + surname")
check(Store.NormalizeName("Bylund-Priest") == "Bylund Priest" and Store.NormalizeName("  Bylund   Priest ") == "Bylund Priest"
  and Store.NormalizeName("Solo") == "Solo" and Store.NormalizeName("") == nil, "link form and spaces normalized")
check(Store.Unesc(Store.Esc("a;b,c=d:e|f%g\nh")) == "a;b,c=d:e|f%g\nh" and not Store.Esc("a;b,c\n"):find("[;,\n]"), "escape round trip")
local parts = Store.Split("a;b;c;d", ";", 3)
check(#parts == 3 and parts[3] == "c;d" and #Store.Split("a;b;c;d", ";") == 4 and #Store.Split("", ";") == 1, "split with a limit keeps the rest")
check(Store.Num(12) == "12" and Store.Num(1.5) == "1.5" and Store.Num(-3) == "-3" and Store.Num(nil) == "" and Store.Num(0.25) == "0.25", "numbers as short text")
local def = Store.datasets.t_snap
local payload = Store.Encode(def, { gold = 123456, note = "a,b;c", resting = false })
local back = Store.Decode(def, payload)
check(back.gold == 123456 and back.note == "a,b;c" and back.resting == false, "encode/decode by fields: " .. payload)
check(Store.Encode(def, { gold = 5 }) == "5" and Store.Decode(def, "5").note == nil and Store.Decode(def, "5").resting == nil,
  "empty trailing fields are not written and come back nil")
check(Store.Decode(def, "7,x,1,future,fields").gold == 7 and Store.Decode(def, "7,x,1,future,fields").resting == true, "unknown extra fields are ignored")
check(Store.Hash("abc") == Store.Hash("abc") and Store.Hash("abc") ~= Store.Hash("abd") and #Store.Hash("") == 8, "hash is stable, 8 hex chars")
check(#Store.Chunk(("x"):rep(450), 200) == 3 and #Store.Chunk("", 200) == 1, "chunking")
check(Store.NewAccountId(function(n) return n end) == "ffffffff", "account id is 8 hex chars")
check(Store.FormatRemaining(0) == nil and Store.FormatRemaining(59) == "1m" and Store.FormatRemaining(3600 * 5 + 720) == "5h 12m"
  and Store.FormatRemaining(86400 + 4 * 3600 + 10) == "1d 4h", "remaining time format")
check(pcall(Store.Register, { name = "bad;name", kind = "snap" }) == false and pcall(Store.Register, { name = "x", kind = "other" }) == false,
  "bad datasets are refused")

section("Snap")
local a = { accounts = {} }
Snap.Put(a, "t_snap", "Bylund Priest", { gold = 100 }, T0)
check(Snap.Get(a, "t_snap", "Bylund Priest").t == T0 and Snap.Get(a, "t_snap", "Nobody") == nil, "put stamps the time")
check(Snap.Merge(a, "t_snap", "Bylund Priest", { gold = 50, t = T0 - 1 }) == false and Snap.Get(a, "t_snap", "Bylund Priest").gold == 100, "older snapshot loses")
check(Snap.Merge(a, "t_snap", "Bylund Priest", { gold = 70, t = T0 }) == false, "same time loses")
check(Snap.Merge(a, "t_snap", "Bylund Priest", { gold = 200, t = T0 + 5 }) == true and Snap.Get(a, "t_snap", "Bylund Priest").gold == 200, "newer snapshot wins")
check(Snap.Merge(a, "nope", "X", { t = 1 }) == false and Snap.Merge(a, "t_log", "X", { t = 1 }) == false, "unknown or wrong-kind dataset refused")
local line = Snap.Line("t_snap", "Na;me", { gold = 9, note = "x;y", t = 77 })
local ds, key, rec = Snap.Parse(line)
check(ds == "t_snap" and key == "Na;me" and rec.gold == 9 and rec.note == "x;y" and rec.t == 77, "snap line round trip: " .. line)
check(Snap.Parse("S;t_snap;;5;1") == nil and Snap.Parse("S;nope;k;5;1") == nil and Snap.Parse("S;t_snap;k;x;1") == nil, "bad snap lines rejected")
Snap.Put(a, "char", "Bylund Priest", { name = "Bylund Priest", class = "PRIEST", account = "acc1", accountLabel = "Main", level = 60 }, T0)
check(a.accounts.acc1.label == "Main" and a.accounts.acc1.lastSeen == T0, "char snapshot carries the account label")
local dig = Snap.Digest(a, "t_snap")
check(#dig == 1 and dig[1] == "S;t_snap;Bylund Priest=" .. (T0 + 5), "snap digest: " .. tostring(dig[1]))
check(#Snap.Newer(a, "t_snap", { ["Bylund Priest"] = T0 }, nil) == 1 and #Snap.Newer(a, "t_snap", { ["Bylund Priest"] = T0 + 5 }, nil) == 0
  and #Snap.Newer(a, "t_snap", {}, "Bylund Priest") == 0, "newer than the peer's; the peer's own character skipped")

section("Log")
local e1 = Log.Append(a, "t_log", "Bylund Priest", { type = "sale", amount = 500, who = "Buyer" }, T0)
local e2 = Log.Append(a, "t_log", "Bylund Priest", { type = "buy", amount = 20 }, T0 + 10)
check(e1.s == 1 and e2.s == 2 and e2.t == T0 + 10 and #Log.List(a, "t_log", "Bylund Priest") == 2, "append numbers entries 1, 2")
local lline = Log.Line("t_log", "Bylund Priest", e1)
local lds, lkey, le = Log.Parse(lline)
check(lds == "t_log" and lkey == "Bylund Priest" and le.s == 1 and le.t == T0 and le.type == "sale" and le.amount == 500 and le.who == "Buyer",
  "log line round trip: " .. lline)
local b = {}
check(Log.Insert(b, "t_log", "K", { s = 5, t = T0 }, T0) and Log.Insert(b, "t_log", "K", { s = 3, t = T0 }, T0)
  and Log.Insert(b, "t_log", "K", { s = 4, t = T0 }, T0) and Log.Insert(b, "t_log", "K", { s = 9, t = T0 }, T0), "insert in any order")
check(Log.Insert(b, "t_log", "K", { s = 4, t = T0 }, T0) == false and Log.Insert(b, "t_log", "K", { s = 0, t = T0 }, T0) == false
  and Log.Insert(b, "t_log", "K", { s = 2.5, t = T0 }, T0) == false and Log.Insert(b, "t_log", "K", { s = 1 }, T0) == false,
  "duplicates and bad numbers refused")
local order = {}
for i, e in ipairs(Log.List(b, "t_log", "K")) do order[i] = e.s end
check(table.concat(order, ",") == "3,4,5,9", "list stays sorted: " .. table.concat(order, ","))
check(Log.RangesText(Log.Ranges(Log.List(b, "t_log", "K"))) == "3-5,9", "ranges 3-5,9")
local pr = Log.ParseRanges("3-5,9,x,12-14")
check(#pr == 3 and pr[1][1] == 3 and pr[1][2] == 5 and pr[2][1] == 9 and pr[2][2] == 9 and pr[3][2] == 14, "ranges parsed")
check(Log.Insert(b, "t_log", "K", { s = 1, t = T0 - 11 * 86400 }, T0) == false, "entries older than the keep limit are not taken in")
local missing = Log.Missing(b, "t_log", { K = { { 3, 4 } } }, T0)
check(#missing == 2, "missing = what the peer's ranges do not cover")
check(#Log.Digest(b, "t_log", T0) == 1 and Log.Digest(b, "t_log", T0)[1] == "L;t_log;K=3-5,9", "log digest")
local c = {}
Log.Insert(c, "t_log", "K", { s = 1, t = T0 - 20 * 86400 })
Log.Insert(c, "t_log", "K", { s = 2, t = T0 - 12 * 86400 })
Log.Insert(c, "t_log", "K", { s = 3, t = T0 - 86400 })
check(#Log.Digest(c, "t_log", T0) == 1 and Log.Digest(c, "t_log", T0)[1] == "L;t_log;K=3", "old entries are left out of the digest")
check(Log.Prune(c, "t_log", T0) == 2 and Log.Count(c, "t_log") == 1 and Log.List(c, "t_log", "K")[1].s == 3, "prune drops entries past the limit")
Log.Insert(c, "t_log", "Old", { s = 7, t = T0 - 30 * 86400 })
check(Log.Prune(c, "t_log", T0) == 0 and Log.List(c, "t_log", "Old")[1].s == 7, "the last entry stays so numbering never restarts")
check(Log.Append(c, "t_log", "Old", { type = "x" }, T0).s == 8, "numbering continues after a prune")

section("Sync")
local A, B = { accounts = {} }, { accounts = {} }
Snap.Put(A, "char", "Bylund Priest", { name = "Bylund Priest", class = "PRIEST", account = "acc1", accountLabel = "Main", level = 60 }, T0)
Snap.Put(A, "t_snap", "Bylund Priest", { gold = 1000 }, T0)
for i = 1, 30 do Log.Append(A, "t_log", "Bylund Priest", { type = "loot", amount = i }, T0 + i) end
Snap.Put(B, "char", "Bylund Mage", { name = "Bylund Mage", class = "MAGE", account = "acc2", level = 20 }, T0)
local NOW = T0 + 100
check(Sync.Summary(A, NOW) == Sync.Summary(A, NOW) and Sync.Summary(A, NOW) ~= Sync.Summary(B, NOW), "summary differs when data differs")
local differ = Sync.Differing(B, Sync.Summary(A, NOW), NOW)
check(table.concat(differ, ",") == "char,t_snap,t_log", "differing datasets: " .. table.concat(differ, ","))
-- B berättar vad den har; A svarar med det B saknar
local digestB = Sync.Digest(B, differ, NOW)
check(digestB:match("^@char,t_snap,t_log\n") and digestB:find("S;char;Bylund Mage=", 1, true), "digest lists its datasets first")
local answer = Sync.Answer(A, digestB, NOW, { skipKey = "Bylund Mage" })
check(#answer == 32 and answer[1]:sub(1, 7) == "S;char;" and answer[2]:sub(1, 9) == "S;t_snap;", "answer: snapshots first (" .. #answer .. " lines)")
check(answer[3]:find(";30;", 1, true) and answer[32]:find(";1;", 1, true), "then log entries newest first")
local bundles = Sync.Bundles(answer, 400)
local maxLen = 0
for _, bu in ipairs(bundles) do maxLen = math.max(maxLen, #bu) end
check(#bundles > 2 and maxLen <= 400, "bundles of whole lines within the size (" .. #bundles .. ")")
local seenSnap, seenLog = 0, 0
local snaps, logs, bad = 0, 0, 0
for i = #bundles, 1, -1 do   -- baklänges: ordningen ska inte spela någon roll
  local s2, l2, b2 = Sync.Apply(B, bundles[i], NOW, { skipKey = "Bylund Mage",
    onSnap = function() seenSnap = seenSnap + 1 end, onLog = function() seenLog = seenLog + 1 end })
  snaps, logs, bad = snaps + s2, logs + l2, bad + b2
end
check(snaps == 2 and logs == 30 and bad == 0 and seenSnap == 2 and seenLog == 30, "apply takes in everything, in any order")
check(Snap.Get(B, "t_snap", "Bylund Priest").gold == 1000 and Log.RangesText(Log.Ranges(Log.List(B, "t_log", "Bylund Priest"))) == "1-30"
  and B.accounts.acc1.label == "Main", "B now has A's snapshot, log and account label")
local s3, l3 = Sync.Apply(B, table.concat(answer, "\n"), NOW)
check(s3 == 0 and l3 == 0, "applying the same lines again changes nothing")
-- nu saknar A bara B:s karaktär
check(table.concat(Sync.Differing(A, Sync.Summary(B, NOW), NOW), ",") == "char", "only the char dataset still differs")
local back2 = Sync.Answer(B, Sync.Digest(A, { "char" }, NOW), NOW, { skipKey = "Bylund Priest" })
check(#back2 == 1 and back2[1]:find("Bylund Mage", 1, true), "B answers with its own character only")
Sync.Apply(A, back2[1], NOW)
check(Sync.Summary(A, NOW) == Sync.Summary(B, NOW) and #Sync.Differing(A, Sync.Summary(B, NOW), NOW) == 0, "after both ways the summaries are equal")
local s4, l4, b4 = Sync.Apply(A, "garbage\nS;nope;k;1;x\nL;t_log;k;x;1;", NOW)
check(s4 == 0 and l4 == 0 and b4 == 3, "bad lines are counted, not taken in")
-- en lucka: B har 1-30, A får fem nya; B frågar och får bara de fem
for i = 31, 35 do Log.Append(A, "t_log", "Bylund Priest", { type = "loot", amount = i }, T0 + i) end
local gap = Sync.Answer(A, Sync.Digest(B, { "t_log" }, NOW), NOW, {})
check(#gap == 5 and gap[1]:find(";35;", 1, true), "only the entries after the peer's range are sent")

section("Load and login (identity import)")
mock.fire("ADDON_LOADED", ADDON_NAME)
local db = ns.db
check(db and _G.BylundForeverDB == db and db.account.id == "aaaaaaaa" and db.account.label == "FIRSTACC", "account id and name taken from CraftCooldowns")
check(db.trusted["Bylund Mage"] == "manual" and db.trusted["Bylund Rogue"] == "auto" and db.trusted["Bylund Priest-Priest"] == nil
  and db.hidden["Bylund Bank"] == true and db.accounts.bbbbbbbb.label == "Second", "trusted, hidden and account names imported")
check(db.imported.identity == "CraftCooldownsDB" and ns.Import.Identity(db) == nil, "identity import runs once")
check(_G.CraftCooldownsDB.account.id == "aaaaaaaa" and _G.CraftCooldownsDB.trusted["Bylund Mage"] == "manual", "the old addon's data is untouched")
mock.fire("PLAYER_LOGIN")
run(4)
local me = Snap.Get(db, "char", "Bylund Priest")
check(ns.PlayerKey() == "Bylund Priest" and me and me.class == "PRIEST" and me.level == 42 and me.account == "aaaaaaaa"
  and me.accountLabel == "FIRSTACC" and me.faction == "Alliance", "the logged-in character's record is written at login")
local t1 = me.t
run(40)
ns.UpdatePlayer()
check(Snap.Get(db, "char", "Bylund Priest").t == t1, "an unchanged character does not get a new time")
bf.player.level = 43
mock.fire("PLAYER_LEVEL_UP", 43)
run(2)
check(Snap.Get(db, "char", "Bylund Priest").level == 43 and Snap.Get(db, "char", "Bylund Priest").t > t1, "level up updates the record")
local chars, accounts = ns.Counts()
check(chars == 1 and accounts == 1, "counts")
check(ns.AccountLabel("aaaaaaaa") == "FIRSTACC" and ns.AccountLabel("bbbbbbbb") == "Second" and ns.AccountLabel("cafe1234") == "Account cafe", "account labels")
ns.SetAccountLabel("  Main  ")
check(db.account.label == "Main" and Snap.Get(db, "char", "Bylund Priest").accountLabel == "Main" and db.accounts.aaaaaaaa.label == "Main",
  "renaming the account reaches the character record")

section("Window")
check(ns.UI.frame and not ns.UI.frame:IsShown() and #ns.UI.tabs.order == 16, "window built at login with sixteen pages")
check(ns.minimap ~= nil, "minimap button")
SlashCmdList.BYLUNDFOREVER("")
check(ns.UI.frame:IsShown() and ns.UI.tabs:Current() == "home", "/bf opens the window on Home")
ns.UI.tabs:Show("history")
check(ns.UI.tabs:Page("history").list ~= nil, "no tab is a placeholder any more")
for _, key in ipairs({ "items", "ledger", "characters", "cooldowns", "rested", "history", "sync", "settings" }) do
  local ok, err = pcall(function() ns.UI.tabs:Show(key) end)
  check(ok and ns.UI.tabs:Current() == key, "tab " .. key .. " opens (" .. tostring(err) .. ")")
end
ns.UI.tabs:Show("characters")
local cp = ns.UI.tabs:Page("characters")
local cl = cp.table
local function cellOf(row, key) for i, c in ipairs(cl.columns) do if c.key == key then return cl.rows[row].cells[i]:GetText() end end end
check(#cl.last.entries == 1 and cl.rows[1].title:GetText():find("Bylund Priest", 1, true) and cl.rows[1].sub:GetText() == "Priest"
  and cellOf(1, "level") == "43" and cellOf(1, "seen"):find("Now", 1, true), "characters page lists the player: " .. tostring(cl.rows[1].sub:GetText()))
Snap.Merge(db, "char", "Bylund Mage", { name = "Bylund Mage", class = "MAGE", account = "bbbbbbbb", level = 20, t = mock.now() - 16 * 86400 })
ns:Fire("DataChanged"); run(1)
check(#cl.last.entries == 2 and cl.rows[2].sub:GetText() == "Mage  |  Second" and cellOf(2, "seen"):find("16 d ago", 1, true), "a synced character shows its account and when it was played: " .. tostring(cellOf(2, "seen")))
Snap.Merge(db, "gold", "Bylund Mage", { copper = 5, t = mock.now() - 7200 })
check(ns.UI_Characters.LastSeen(db, "Bylund Mage") == mock.now() - 7200, "last played is the newest reading of any kind")
db.snap.gold["Bylund Mage"] = nil
check(not cp.toggle:IsShown(), "no button without hidden characters")
db.hidden["Bylund Mage"] = true; cp.Refresh()
check(#cl.last.entries == 1 and cp.toggle:IsShown() and cp.toggle:GetText() == "Show hidden (1)", "hidden characters are left out")
mock.click(cp.toggle); run(1)
mock.click(cl.headers[1])
check(#cl.last.entries == 2 and cl.rows[2].entry.hidden and cl.rows[2].sub:GetText():find("Hidden", 1, true), "the button shows them, last although B-M sorts before B-P")
mock.click(cp.toggle); run(1)
db.hidden["Bylund Mage"] = nil; cp.Refresh()
mock.click(cl.rows[2], "RightButton")
check(W.IsPopupShown(), "right-clicking a character opens its menu")
W.ClosePopup()

section("One character's page")
do
  local tabs = ns.UI.tabs
  local now = mock.now()
  local key = "Bylund Mage"
  Snap.Merge(db, "gold", key, { copper = 420000, t = now })
  Snap.Merge(db, "inv_bags", key, { items = { [2589] = { n = 3, b = 1 } }, t = now })
  Snap.Merge(db, "inv_bank", key, { items = { [2589] = { n = 2, b = 0 }, [2592] = { n = 5, b = 0 } }, t = now })
  Snap.Put(db, "lock", key, { list = { { name = "Molten Core", exp = now + 86400, kills = 3, total = 10, raid = true } } }, now)
  ns.Log.Append(db, "ledger", key, { type = "RP", copper = -2500, t = now - 60 }, now)
  Snap.Merge(db, "cd", key, { name = key, class = "MAGE", account = "bbbbbbbb", level = 20, updatedAt = now, t = now, cds = { ["alch-transmute"] = { expiresAt = now - 5, spellID = 17187 } } })
  for _, r in ipairs(cl.rows) do if r.entry and r.entry.key == key then mock.click(r) break end end
  local p = tabs:Page("character")
  check(tabs:Current() == "character" and tabs:Section() == "characters" and p.model.key == key and p.name:GetText():find(key, 1, true), "a click opens the character's own page")
  check(tabs.subs.character == nil and not tabs.subs.characters.on, "it has no name in the heading row")
  check(p.cards.gold.value:GetText():find("42g", 1, true) and p.cards.items.sub:GetText():find("Mail", 1, true), "gold, and what has not been read: " .. tostring(p.cards.items.sub:GetText()))
  local rag
  for _, r in ipairs(p.model.items) do if r.item == 2589 then rag = r end end
  check(#p.model.items == 2 and rag.total == 6 and #p.items.last.entries == 2, "its items, bags and bank added up")
  check(#p.model.cds == 1 and p.cds:IsShown() and p.cds.rows[1].when:GetText():find("Ready", 1, true), "its cooldowns")
  check(p.locks:IsShown() and p.locks.rows[1].title:GetText():find("3/10", 1, true), "its lockouts")
  check(#p.model.changes == 1 and p.changes.rows[1].when:GetText():find("-25s", 1, true), "its latest gold change: " .. tostring(p.changes.rows[1].when:GetText()))
  mock.click(p.more)
  check(W.IsPopupShown(), "More opens the menu")
  W.ClosePopup()
  mock.click(p.changes.rows[1])
  check(tabs:Current() == "ledger" and db.ledgerUI.search == key, "a gold change opens Every change for the character")
  db.ledgerUI.search = nil
  ns.UI_Character.Open(key)
  mock.click(p.back)
  check(tabs:Current() == "ledger", "Back goes to the page you came from")
  ns.UI_Character.Open(key)
  mock.click(tabs.nav.characters)
  check(tabs:Current() ~= "character", "the menu goes to the list, not to the last character")
  db.characterUI.key = "Gone Person"
  tabs:Show("character")
  check(p.model.key == ns.PlayerKey() and p.model.me, "an unknown character falls back to the one you play")
  db.snap.gold[key], db.snap.inv_bags[key], db.snap.inv_bank[key], db.snap.lock[key], db.snap.cd[key], db.log.ledger[key] = nil, nil, nil, nil, nil, nil
  tabs:Show("characters")
end
check(ns.UI.frame.status:GetText():find("2 characters on 2 accounts  |  no other account online", 1, true) == 1
  and ns.UI.frame.status:GetText():find("Second not synced yet", 1, true) ~= nil, "status line, with the account that has never synced: " .. tostring(ns.UI.frame.status:GetText()))
ns.UI.tabs:Show("settings")
check(ns.UI.tabs:Page("settings").account:GetText() == "Main", "settings show the account name")
ns.UI.tabs:Show("data")
local st = ns.UI.tabs:Page("data")
check(st.info:GetText():find("2 characters on 2 accounts", 1, true) and not st.info:GetText():find("account id", 1, true), "Data says what is saved")
mock.click(st.checks.debug)
check(st.info:GetText():find("account id aaaaaaaa", 1, true) or (st.Refresh() or st.info:GetText():find("account id aaaaaaaa", 1, true)), "the account id is there for troubleshooting")
mock.click(st.checks.debug)
mock.click(st.buttons.resetAll)
mock.acceptPopup()
check(ns.db ~= db and ns.db.account.id == "aaaaaaaa" and next(ns.db.trusted) == nil and Snap.Get(ns.db, "char", "Bylund Priest") ~= nil
  and Snap.Get(ns.db, "char", "Bylund Mage") == nil, "delete all data keeps the account id and re-adds the player")
mock.click(st.buttons.import)
check(ns.db.trusted["Bylund Mage"] == "manual" and ns.db.account.label == "FIRSTACC", "the import button brings name and trust back")
SlashCmdList.BYLUNDFOREVER("sync")
check(ns.UI.tabs:Current() == "sync", "/bf sync opens the Sync tab")
local sy = ns.UI.tabs:Page("sync")
check(#sy.list.entries == 2 and sy.list.rows[1].badge:GetText() == "Trusted" and sy.stats:GetText():find("This session: sent", 1, true),
  "sync tab lists the trusted characters and the session numbers")
check(not sy.stats:IsShown() and not sy.testButton:IsShown() and sy.syncButton:IsShown() and not sy.steps:IsShown(), "the numbers and the speed test are for troubleshooting")
do
  local trusted, pending = ns.db.trusted, ns.db.pending
  ns.db.trusted, ns.db.pending = {}, {}
  ns.db.settings.debug = true
  sy.Refresh()
  check(sy.steps:IsShown() and not sy.syncButton:IsShown() and sy.stats:IsShown() and sy.testButton:IsShown(), "no accounts yet: how to connect them")
  mock.click(sy.autoSync)
  check(ns.db.settings.autoSync == false, "automatic sync is switched on the Accounts page")
  mock.click(sy.autoSync)
  ns.db.trusted, ns.db.pending, ns.db.settings.debug = trusted, pending, false
end

io.write(("\nunit: %d passed, %d failed\n"):format(PASSED, FAILED))
return FAILED == 0
