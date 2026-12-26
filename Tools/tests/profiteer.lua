-- Tester för M6: importen från Forever Profiteer (ImportProfiteer.lua). Körs efter boot.lua med inloggning och
-- FP_DATA (run.py), som lägger upp ForeverProfiteerDB i samma form som den riktiga sparfilen.
local Store, Snap, Log, L, FP = ns.Store, ns.Snap, ns.Log, ns.L, ns.ImportProfiteer
local db = ns.db
local me = ns.PlayerKey()
local now = mock.now()
local function led(key) return Log.List(db, "ledger", key) end
local function find(key, t) for _, e in ipairs(led(key)) do if e.t == t then return e end end return {} end

section("Keys")
check(FP.Key("Bylund Shamani-?") == "Bylund Shamani" and FP.Key("Bylund Priest") == "Bylund Priest" and FP.Key(nil) == nil, "the realm mark is cut off")

section("Import")
run(5)
bf.money = 500000; mock.fire("PLAYER_MONEY")
bf.money = 500100; mock.fire("PLAYER_MONEY"); run(2)       -- vår egen första post för den inloggade: gränsen
local own = led(me)[1]
check(own and own.copper == 100, "own entry before the import")
local goldBefore = #Log.List(db, "goldlog", me)
local r = FP.Run(db, mock.now())
check(r and r.chars == 2 and r.already == 0, "two characters found: " .. tostring(r and r.chars))
check(r.tx == 9 and r.skipped == 2, "entries taken and skipped: " .. r.tx .. " / " .. r.skipped)
local alt = "Bylund Shamani"
check(#led(alt) == 8 and #led(me) == 2, "entries per character")
local e = find(alt, now - 9000)
check(e.type == "VS" and e.copper == 1563 and e.item == 1829 and e.qty == 1 and e.name == nil, "vendor sale with item")
e = find(alt, now - 8900)
check(e.type == "AS" and e.copper == 293800 and e.name == "Arcanite Bar" and e.item == nil and e.who == nil, "auction sale keeps the name when there is no id")
e = find(alt, now - 8800)
check(e.type == "AB" and e.copper == -175 and e.item == 17057 and e.qty == 20, "auction purchase is spending")
e = find(alt, now - 8700)
check(e.type == "XO" and e.copper == -300 and e.who == me, "mail to an own character is a transfer, whatever the capitals: " .. tostring(e.type) .. " " .. tostring(e.who))
e = find(alt, now - 8600)
check(e.type == "QR" and e.copper == 6500 and e.name == nil, "quest reward")
e = find(alt, now - 8500)
check(e.type == "MO" and e.who == "Some Guy", "mail to someone else")
check(find(alt, now - 8400).type == "FL" and find(alt, now - 8300).type == "LT", "flight and loot")
check(find(me, now - 7000).type == "RP" and find(me, now + 500).type == nil, "the logged-in character: only what is older than its own first entry")
local list = led(alt)
local ordered = true
for i = 2, #list do if list[i].t < list[i - 1].t or list[i].s ~= list[i - 1].s + 1 then ordered = false end end
check(ordered, "sequence numbers follow time")
local ch = Snap.Get(db, "char", alt)
check(ch and ch.class == "SHAMAN" and ch.level == 33 and ch.account == db.account.id, "the character is created")

section("Gold history")
check(r.gold == 3, "gold points: " .. r.gold)
local pts = ns.Gold.CharPoints(db, alt)
check(#pts == 2 and pts[1][2] == 189211 and pts[2][2] == 288054 and ns.Gold.Of(db, alt) == 288054, "points closer than ten minutes are thinned; newest is the balance")
check(#Log.List(db, "goldlog", me) == goldBefore + 1, "the logged-in character gets the point before its own first")

section("Again")
local n = #led(alt)
local r2 = FP.Run(db, mock.now())
check(r2.chars == 0 and r2.already == 2 and r2.tx == 0 and #led(alt) == n, "a second import adds nothing")
local t = ns.Ledger.Totals(ns.Ledger.Rows(db, { scope = { key = alt } }))
check(t.income == 1563 + 293800 + 6500 + 120 and t.spending == 175 + 30 + 297 and t.moved == 0, "totals from imported entries")

section("Settings button")
ns.UI:ShowTab("data")
local sp = ns.UI.tabs:Page("data")
mock.click(sp.buttons.importFP)
check(mock.lastPrint():find("Nothing new", 1, true), "button reports: " .. tostring(mock.lastPrint()))
db.imported.profiteer = {}
db.log.ledger[alt] = nil
mock.click(sp.buttons.importFP)
check(#led(alt) == 8 and mock.lastPrint():find("Left out", 1, true), "button imports: " .. tostring(mock.lastPrint()))
_G.ForeverProfiteerDB = nil
check(FP.Run(db, mock.now()) == nil, "without Forever Profiteer there is nothing to import")
mock.click(sp.buttons.importFP)
check(mock.lastPrint():find("Nothing to import", 1, true), "and the button says so")

io.write(("\nprofiteer: %d passed, %d failed\n"):format(PASSED, FAILED))
return FAILED == 0
