-- Tester för Leveling: spelad tid och XP per level, /played, levelbyten, Leveling-fliken.
-- Körs efter boot.lua med inloggning (run.py). bf.xp / bf.xpMax / bf.player.level styr vad spelet svarar.
local Store, Snap, Log, W, L, LV = ns.Store, ns.Snap, ns.Log, ns.W, ns.L, ns.Leveling
local db = ns.db
local me = ns.PlayerKey()
local asked = 0
_G.RequestTimePlayed = function() asked = asked + 1 end
local function now() return Snap.Get(db, "lvlnow", me) end
local function done() return Log.List(db, "lvl", me) end
local function gain(xp) bf.xp = bf.xp + xp; mock.fire("PLAYER_XP_UPDATE", "player") end
local level0 = bf.player.level

section("Rates")
check(LV.Rate(10000, 3600) == 10000 and LV.Rate(5000, 1800) == 10000 and LV.Rate(100, 30) == nil and LV.Rate(0, 500) == nil, "XP per hour")
check(ns.UI_Leveling.Short(14230) == "14.2k" and ns.UI_Leveling.Short(950) == "950" and ns.UI_Leveling.Short(1250000) == "1.25M" and ns.UI_Leveling.Short(nil) == "-", "short numbers")

section("First login")
run(5)
local r = now()
check(r and r.level == level0 and r.xp == 2000 and r.max == 10000 and r.exact == 0, "the level in progress is read")
run(6)
check(asked == 1, "the addon asks for /played once, because it has no time for this level")
mock.fire("TIME_PLAYED_MSG", 500000, 1800)
r = now()
check(r.secs == 1800 and r.exact == 1, "the game's own time on the level is used")
run(600)
check(math.abs(LV.state().secs - 2400) <= 31, "time played counts up: " .. LV.state().secs)
gain(3000)
check(LV.state().xp == 5000, "XP follows")
mock.fire("QUEST_TURNED_IN", 1, 1500, 0)
local s = LV.Summary(db, me)
check(s.level == level0 and s.levels == 0 and s.rate and s.eta and s.eta > 0, "summary for the level in progress")

section("Level up")
run(1200)
bf.player.level, bf.xp, bf.xpMax = level0 + 1, 300, 12000
mock.fire("PLAYER_LEVEL_UP", level0 + 1)
local e = done()[1]
check(#done() == 1 and e.level == level0 and e.xp == 10000 and e.exact == 1 and e.quest == 1500 and math.abs(e.secs - 3600) <= 61,
  "the completed level is written: " .. tostring(e.secs) .. " s")
mock.fire("PLAYER_XP_UPDATE", "player")
r = now()
check(r.level == level0 + 1 and r.xp == 300 and r.max == 12000 and r.secs == 0 and r.exact == 1, "the new level starts from zero and is exact")
mock.fire("PLAYER_LEVEL_UP", level0 + 1)
check(#done() == 1, "the same level is not written twice")
run(3600)
gain(6000)
local rows = LV.Levels(db, me)
check(#rows == 2 and rows[1].level == level0 and not rows[1].current and rows[2].current and rows[2].max == 12000, "rows: done levels, then the one in progress")
check(math.abs(rows[1].rate - 10000) < 200 and math.abs(rows[2].rate - 6300) < 200, "XP per hour per level: " .. tostring(rows[1].rate) .. " / " .. tostring(rows[2].rate))
s = LV.Summary(db, me)
check(s.levels == 1 and s.level == level0 + 1 and math.abs(s.total - 7200) < 100 and math.abs(s.eta - 3260) < 200, "summary: " .. tostring(s.total) .. " s, eta " .. tostring(s.eta))

section("Gaps and bad readings")
local before = LV.state().secs
bf.xp, bf.xpMax = 0, 0
mock.fire("PLAYER_XP_UPDATE", "player")
check(LV.state().xp == 6300 and LV.state().max == 12000, "zeros from the game are ignored")
bf.xp, bf.xpMax = 6300, 12000
mock.fire("PLAYER_LOGOUT")
check(now().xp == 6300 and now().secs >= before, "logging out saves the time, not the XP")
local line = Snap.Line("lvlnow", me, now())
local ds, key, back = Snap.Parse(line)
check(ds == "lvlnow" and back.level == level0 + 1 and back.max == 12000 and back.exact == 1, "snapshot round trip")
ds, key, back = Log.Parse(Log.Line("lvl", me, done()[1]))
check(ds == "lvl" and back.level == level0 and back.quest == 1500, "entry round trip")

section("Other characters")
Snap.Merge(db, "char", "Bylund Mage", { name = "Bylund Mage", class = "MAGE", account = "bbbbbbbb", accountLabel = "Second", level = 20, t = mock.now() })
Snap.Merge(db, "lvlnow", "Bylund Mage", { level = 20, xp = 100, max = 5000, secs = 30, quest = 0, exact = 0, t = mock.now() })
Log.Insert(db, "lvl", "Bylund Mage", { s = 1, t = mock.now() - 500, level = 19, secs = 7200, xp = 4000, quest = 0, exact = 0 }, mock.now())
local list = LV.Chars(db)
check(#list == 2 and list[1].key == me and list[2].key == "Bylund Mage" and list[2].rate == nil and list[2].avg == LV.Rate(4100, 7230), "all characters, highest level first")
check(#LV.Chars(db, { account = "bbbbbbbb" }) == 1, "per account")
db.hidden["Bylund Mage"] = true
check(#LV.Chars(db) == 1, "hidden characters are left out")
db.hidden["Bylund Mage"] = nil

section("Leveling tab")
ns.UI:ShowTab("leveling")
local lp = ns.UI.tabs:Page("leveling")
check(ns.UI.tabs:Current() == "leveling" and lp.chars:IsShown() and not lp.levels:IsShown() and #lp.model.chars == 2, "opens on all characters")
check(lp.chars.rows[1].title:GetText():find("Bylund", 1, true) and lp.chars.rows[1].meter.bar:IsShown() and lp.chars.rows[1].meter.left:GetText():find("%", 1, true)
  and not lp.back:IsShown(), "a row has the name and a bar for the level in progress")
db.levelingUI.char = "Bylund Mage"
lp.Refresh()
check(lp.levels:IsShown() and #lp.model.levels == 2 and lp.summary:GetText():find("Level 20", 1, true) and lp.summary:GetText():find("1 level tracked", 1, true),
  "one character, level by level: " .. tostring(lp.summary:GetText()))
db.levelingUI.char = me
lp.Refresh()
check(lp.summary:GetText():find("next level in", 1, true), "the logged-in character shows the pace now")
mock.click(lp.played)
check(asked == 2, "the button asks for /played")
check(lp.back:IsShown(), "a way back to everyone")
mock.click(lp.back)
check(db.levelingUI.char == nil and lp.chars:IsShown(), "the button goes back")
db.levelingUI.char = "Gone Person"
lp.Refresh()
check(db.levelingUI.char == nil and lp.chars:IsShown(), "an unknown character falls back to all")

section("Every class to 60")
do
  check(LV.XPFor(1) == 400 and LV.XPFor(15) == 14400 and LV.XPFor(29) == 44300 and LV.XPFor(43) == 106300 and LV.XPFor(59) == 209800,
    "XP per level follows the game's table")
  local d = setmetatable({}, { __index = db })   -- egen data: bara det som läggs upp här
  d.snap, d.log, d.hidden = { char = {}, lvlnow = {} }, { lvl = {} }, {}
  local function char(key, class, level, xp)
    d.snap.char[key] = { name = key, class = class, level = level, t = 1 }
    if xp then d.snap.lvlnow[key] = { level = level, xp = xp, max = LV.XPFor(level), secs = 100, quest = 0, exact = 1, t = 1 } end
  end
  local g = LV.Goal(d)
  local per = g.perClass
  check(g.count == 9 and g.done == 0 and g.earned == 0 and g.pct == 0 and g.total == 9 * per and per > 4000000 and g.secs == nil,
    "no characters: nothing done, " .. tostring(per) .. " XP per class")
  char("A Warrior", "WARRIOR", 60)
  char("A Mage", "MAGE", 30, 0)
  char("B Mage", "MAGE", 12, 500)
  char("A Druid", "DRUID", 59, LV.XPFor(59) / 2)
  g = LV.Goal(d)
  local by = {}
  for _, c in ipairs(g.classes) do by[c.class] = c end
  check(g.done == 1 and by.WARRIOR.done and by.WARRIOR.pct == 1 and g.classes[1].class == "WARRIOR", "a level 60 character finishes its class")
  check(by.MAGE.key == "A Mage" and by.MAGE.pct > 0.08 and by.MAGE.pct < 0.2, "the furthest character counts, and level 30 is far from halfway: " .. tostring(by.MAGE.pct))
  check(math.abs(by.DRUID.left - LV.XPFor(59) / 2) < 1 and by.DRUID.pct > 0.97, "half of the last level is left at 59.5")
  check(by.ROGUE.key == nil and by.ROGUE.earned == 0, "a class without a character counts as nothing done")
  check(math.abs(g.pct - (per + by.MAGE.earned + by.DRUID.earned) / (9 * per)) < 1e-9 and g.left == g.total - g.earned, "the total is the sum in XP")
  d.hidden["A Mage"] = true
  check((function() for _, c in ipairs(LV.Goal(d).classes) do if c.class == "MAGE" then return c.key end end end)() == "B Mage", "hidden characters are left out")
  d.hidden["A Mage"] = nil
  -- takt: en avklarad level 59 på en timme -> halva level 59 tar en halvtimme
  d.log.lvl["A Druid"] = { list = { { s = 1, t = 1, level = 58, secs = 3600, xp = LV.XPFor(58), quest = 0, exact = 1 } } }
  g = LV.Goal(d)
  for _, c in ipairs(g.classes) do by[c.class] = c end
  local expect = LV.XPFor(59) / 2 / LV.XPFor(58) * 3600
  check(by.DRUID.secs and math.abs(by.DRUID.secs - expect) < 2 and g.secs and g.secs > by.DRUID.secs, "time left from the measured pace: " .. tostring(by.DRUID.secs))
end
db.levelingUI.char = nil
lp.Refresh()
do
  local g = lp.model.goal
  check(lp.goal:IsShown() and g and #lp.goal.cells == 9 and lp.goal.text:GetText():find("Every class to 60", 1, true), "the tab shows the goal: " .. tostring(lp.goal.text:GetText()))
  check(math.abs(lp.goal.bar.value - g.pct) < 1e-9 and lp.goal.cells[1].data == g.classes[1] and math.abs(lp.goal.cells[1].bar.value - g.classes[1].pct) < 1e-9,
    "the bars follow the numbers")
  db.levelingUI.char = "Bylund Mage"
  lp.Refresh()
  check(not lp.goal:IsShown(), "one character: the goal is hidden")
  db.levelingUI.char = nil
  lp.Refresh()
end

io.write(("\nleveling: %d passed, %d failed\n"):format(PASSED, FAILED))
return FAILED == 0
