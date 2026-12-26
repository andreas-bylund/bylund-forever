-- Tester för M3: Gold (lagring, serier, nyckeltal, läsning), Forget, W.Chart, flikarna Overview och Characters.
-- Körs efter boot.lua med inloggning (run.py), utan gamla addoner.
local Store, Snap, Log, W, L, Gold = ns.Store, ns.Snap, ns.Log, ns.W, ns.L, ns.Gold
local T0 = 1760000000
local G = 10000

section("Gold.Record")
local d = { accounts = {} }
local ok, lines = Gold.Record(d, "A One", 100 * G, T0)
check(ok and #lines == 2 and lines[1]:sub(1, 9) == "L;goldlog" and lines[2]:sub(1, 6) == "S;gold" and Gold.Of(d, "A One") == 100 * G,
  "first value: a history point and the snapshot")
ok, lines = Gold.Record(d, "A One", 100 * G, T0 + 50)
check(ok == false and #lines == 0, "same value changes nothing")
ok, lines = Gold.Record(d, "A One", 120 * G, T0 + 120)
check(ok and #lines == 1 and #Log.List(d, "goldlog", "A One") == 1 and Gold.Of(d, "A One") == 120 * G, "a change within 10 minutes only moves the snapshot")
ok, lines = Gold.Record(d, "A One", 90 * G, T0 + 86400)
local list = Log.List(d, "goldlog", "A One")
check(ok and #lines == 3 and #list == 3 and list[2].copper == 120 * G and list[2].t == T0 + 120 and list[3].copper == 90 * G and list[3].s == 3,
  "after a pause the value that was held is written too, at its own time")
local pts = Gold.CharPoints(d, "A One")
check(#pts == 3 and pts[1][1] == T0 and pts[3][2] == 90 * G, "points: the history")
Gold.Record(d, "A One", 95 * G, T0 + 86400 + 60)
pts = Gold.CharPoints(d, "A One")
check(#pts == 4 and pts[4][1] == T0 + 86400 + 60 and pts[4][2] == 95 * G, "points: the snapshot is the last point when newer")
local ds, key, e = Log.Parse(Log.Line("goldlog", "A One", list[3]))
check(ds == "goldlog" and key == "A One" and e.copper == 90 * G and e.s == 3, "history entry round trip")

section("Gold.Series")
Snap.Merge(d, "char", "A One", { name = "A One", account = "aaaaaaaa", t = T0 })
Snap.Merge(d, "char", "B Two", { name = "B Two", account = "bbbbbbbb", t = T0 })
Gold.Record(d, "B Two", 50 * G, T0 + 43200)
local s = Gold.Series(d, nil, T0 - 3600, T0 + 2 * 86400)
check(s[1][1] == T0 - 3600 and s[1][2] == 150 * G, "before its first point a character counts with its first value: " .. s[1][2] / G)
check(s[#s][1] == T0 + 2 * 86400 and s[#s][2] == 145 * G, "the end is the sum of what everyone has now")
local at = {}
for _, p in ipairs(s) do at[p[1]] = p[2] end
check(at[T0 + 120] == 170 * G and at[T0 + 86400] == 140 * G and #s == 7, "every change is a point: " .. #s)
local st = Gold.Stats(s)
check(st.high == 170 * G and st.low == 140 * G and st.change == -5 * G and st.first == 150 * G and st.last == 145 * G, "high, low and change")
check(math.abs(st.perDay - (-5 * G) / ((2 * 86400 + 3600) / 86400)) < 1, "per day")
check(Gold.Stats({}) == nil, "no points, no numbers")
local one = Gold.Series(d, { account = "bbbbbbbb" }, T0, T0 + 86400)
check(#one == 3 and one[1][2] == 50 * G and Gold.Total(d, { account = "bbbbbbbb" }) == 50 * G and select(2, Gold.Total(d)) == 2, "one account")
check(#Gold.Series(d, { key = "A One" }, T0, T0 + 10) == 2 and #Gold.Series(d, { key = "Nobody" }, T0, T0 + 10) == 0, "one character, and nobody")
check(Gold.Change(d, "A One", 3600, T0 + 86400 + 100) == -25 * G and Gold.Change(d, "Nobody", 3600, T0) == nil, "change for one character")
check(Gold.PeriodStart(d, nil, "7d", T0 + 86400) == T0 + 86400 - 7 * 86400 and Gold.PeriodStart(d, nil, "all", T0 + 5 * 86400) == T0, "period start")
local big = { accounts = {} }
for i = 1, 1000 do Log.Append(big, "goldlog", "C Three", { copper = i * G, t = T0 + i * 600 }, T0) end
Snap.Put(big, "gold", "C Three", { copper = 1000 * G }, T0 + 1000 * 600)
local sampled = Gold.Series(big, nil, T0, T0 + 1000 * 600)
check(#sampled <= 300 and sampled[#sampled][2] == 1000 * G and sampled[1][2] == 1 * G, "a long history is sampled down: " .. #sampled)

section("Reading the player's gold")
local db = ns.db
local me = ns.PlayerKey()
run(5)
check(Gold.Of(db, me) == nil, "a zero at login is not saved")
bf.money = 150 * G
mock.fire("PLAYER_MONEY"); run(2)
check(Gold.Of(db, me) == 150 * G and #Log.List(db, "goldlog", me) == 1, "gold is read on PLAYER_MONEY")
bf.money = 0
run(35)
check(Gold.Of(db, me) == 150 * G, "a zero from the timer is ignored")
mock.fire("PLAYER_MONEY"); run(2)
check(Gold.Of(db, me) == 0, "a real zero (spent it all) is saved")
bf.money = 200 * G
mock.fire("PLAYER_MONEY"); run(2)

section("Forget")
local old = mock.now() - 5000
Snap.Merge(db, "char", "Bylund Mage", { name = "Bylund Mage", class = "MAGE", account = "bbbbbbbb", accountLabel = "Second", level = 20, t = old })
Gold.Record(db, "Bylund Mage", 300 * G, old)
Gold.Record(db, "Bylund Mage", 320 * G, old + 1000)
db.hidden["Bylund Mage"] = true
check(ns.Forget.Character(me) == false and Snap.Get(db, "char", me) ~= nil, "the character you play cannot be forgotten")
check(ns.Forget.Character("Bylund Mage") and Snap.Get(db, "char", "Bylund Mage") == nil and Gold.Of(db, "Bylund Mage") == nil
  and #Log.List(db, "goldlog", "Bylund Mage") == 0 and db.hidden["Bylund Mage"] == nil, "forgetting removes the character and its data")
check(Snap.Merge(db, "char", "Bylund Mage", { name = "Bylund Mage", t = old + 10 }) == false
  and Log.Insert(db, "goldlog", "Bylund Mage", { s = 1, t = old, copper = 1 }, mock.now()) == false, "older records are refused afterwards")
check(Log.Append(db, "goldlog", "Bylund Mage", { copper = 5 }, mock.now() + 60).s == 3, "history numbering does not start over")
run(2)
check(Snap.Merge(db, "char", "Bylund Mage", { name = "Bylund Mage", account = "bbbbbbbb", t = mock.now() + 60 }) == true, "a newer record brings it back")
local line = Snap.Line("forgot", "Bylund Mage", Snap.Get(db, "forgot", "Bylund Mage"))
local other = { accounts = {} }
Snap.Merge(other, "char", "Bylund Mage", { name = "Bylund Mage", t = old })
Gold.Record(other, "Bylund Mage", 300 * G, old)
ns.Sync.Apply(other, line, mock.now(), {})
check(Snap.Get(other, "char", "Bylund Mage") == nil and Gold.Of(other, "Bylund Mage") == nil and Snap.Get(other, "forgot", "Bylund Mage") ~= nil,
  "the forget record purges on the account that receives it: " .. line)
Gold.Record(db, "Bylund Mage", 300 * G, mock.now() + 61)

section("W.Chart")
local host = CreateFrame("Frame")
local c = W.Chart(host, { formatValue = function(v) return ("%dg"):format(math.floor(v / G)) end, emptyText = "Nothing yet" })
c.plot:SetSize(600, 200)
c:SetData({})
check(c.empty:IsShown() and c.used.line == 0 and c.drawn == nil, "no data: the empty text")
c:SetData({ { label = "Total", points = { { T0, 100 * G }, { T0 + 100, 200 * G }, { T0 + 200, 150 * G } } } })
check(not c.empty:IsShown() and c.used.line == 2 and c.used.fill == 200 and c.used.grid == 5 and c.used.label == 11, "one series: 2 segments, fill, grid and labels")
check(c.drawn.low < 100 * G and c.drawn.high > 200 * G and c.drawn.low >= 0, "the axis has some air and does not go below zero")
local t, values = c:Hover(150)
check(t == T0 + 50 and #values == 1 and values[1].value == 150 * G and c.cursor:IsShown(), "hover reads the value between two points")
check(c:Hover(nil) == nil and not c.cursor:IsShown() and c:Hover(700) == nil, "leaving hides the marker")
c:SetData({ { label = "Main", color = { 1, 0, 0 }, points = { { T0, 1 }, { T0 + 100, 2 } } }, { label = "Second", color = { 0, 1, 0 }, points = { { T0, 5 }, { T0 + 100, 5 } } } })
check(c.used.line == 1 and c.used.flat == 1 and c.used.fill == 0 and #c:ValuesAt(T0 + 50) == 2 and c:ValuesAt(T0 + 50)[1].value == 1.5, "two series: no fill, both read at hover")
c:SetData({ { points = { { T0, 7 * G }, { T0 + 100, 7 * G } } } }, T0 - 100, T0 + 200)
check(c.drawn.t0 == T0 - 100 and c.drawn.t1 == T0 + 200 and c.drawn.low < 7 * G and c.drawn.high > 7 * G, "a flat line still gets an axis; the span can be given")
check(W.ChartInterpolate({ { 0, 0 }, { 10, 100 } }, -5) == 0 and W.ChartInterpolate({ { 0, 0 }, { 10, 100 } }, 99) == 100 and W.ChartInterpolate({}, 1) == nil, "outside the points")

do
  c:SetData({ { points = { { T0, 7 * G }, { T0 + 50, 7 * G }, { T0 + 100, 9 * G } } } }, T0 - 100, T0 + 100)
  check(c.used.flat == 1 and c.used.line == 1 and c.used.fill == 100, "a level stretch is drawn as a texture; no fill before the first point: " .. c.used.fill)
  c.opts.trim = true
  c:SetData({ { points = { { T0 - 5 * 86400, 1 }, { T0, 2 } } } }, T0 - 30 * 86400, T0)
  check(c.drawn.t0 == T0 - 5 * 86400, "trim: the axis starts at the first point")
  c:SetData({ { points = { { T0 - 60, 1 }, { T0, 2 } } } }, T0 - 30 * 86400, T0)
  check(c.drawn.t0 == T0 - 86400, "but shows at least a day")
end

section("Overview")
ns.UI:ShowTab("overview")
local ov = ns.UI.tabs:Page("overview")
ov.chart.plot:SetSize(700, 260)
ov.Refresh()
local m = ov.model
check(ns.UI.tabs:Current() == "overview" and m.count == 2 and m.total == 500 * G and #m.accounts == 2 and #m.series == 1, "all accounts: one total line")
check(ov.cards.total.value:GetText() == "500g 00s 00c" and ov.cards.total.sub:GetText():find("2 characters", 1, true), "gold on hand card: " .. tostring(ov.cards.total.sub:GetText()))
check(ov.chart.used.line > 0 and ov.per:IsShown() and not ov.char:IsShown(), "the chart is drawn; Per account is offered")
mock.click(ov.per)
m = ov.model
check(db.overview.perAccount == true and m.perAccount and #m.series == 2 and ov.legend[1]:IsShown() and ov.legend[2]:IsShown(), "per account: one line each and a legend")
mock.click(ov.legend[2])
check(#ov.model.series == 1 and next(db.overview.off) ~= nil, "an account can be switched off")
mock.click(ov.legend[2])
mock.click(ov.account)
check(W.IsPopupShown(), "the account selector opens")
W.ClosePopup()
db.overview.account = db.account.id
ov.Refresh()
check(ov.model.total == 200 * G and ov.char:IsShown() and not ov.per:IsShown() and #ov.char.options == 2 and not ov.model.perAccount, "one account: its characters can be picked")
db.overview.account, db.overview.char = "bbbbbbbb", "Bylund Mage"
ov.Refresh()
check(ov.model.total == 300 * G and ov.model.scope.key == "Bylund Mage", "one character")
db.overview.account = "gone"
ov.Refresh()
check(db.overview.account == "all" and db.overview.char == nil, "an account that no longer exists falls back to all")
check(ov.foot:GetText():find("Highest", 1, true) and ov.foot:GetText():find("Lowest", 1, true), "highest and lowest under the chart: " .. tostring(ov.foot:GetText()))

section("Characters")
ns.UI:ShowTab("characters")
local cp = ns.UI.tabs:Page("characters")
check(cp.total:GetText() == "Gold on hand: 500g 00s 00c on 2 characters", "total line: " .. tostring(cp.total:GetText()))
local got = {}
for i, e in ipairs(cp.table.last.entries) do
  for c, col in ipairs(cp.table.columns) do if col.key == "gold" then got[e.key] = cp.table.rows[i].cells[c]:GetText() end end
end
check(got[me] == "200g" and got["Bylund Mage"] == "300g", "each character's gold: " .. tostring(got[me]))
mock.enter(cp.table.rows[1])
check(table.concat(GameTooltip._lines, "\n"):find("Gold in 7 days", 1, true), "the change is in the tooltip")

io.write(("\ngold: %d passed, %d failed\n"):format(PASSED, FAILED))
return FAILED == 0
