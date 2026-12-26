-- Sidomenyn (W.SideMenu, avsnitten i UI\Shell.lua), Home (UI\Home.lua) och uppgraderingen från flikarna.
-- Körs efter boot.lua med NO_LOGIN = true, så en gammal sparfil kan läggas in först.
local G = 10000
local now = mock.now()
_G.BylundForeverDB = { account = { id = "aaaaaaaa", label = "Main" }, imported = { identity = "none" }, tab = "ledger",
  window = { point = "TOP", x = 5, y = -20, w = 880, h = 600, scale = 0.9 } }
mock.fire("ADDON_LOADED", ADDON_NAME)
mock.fire("PLAYER_LOGIN")
local db, W, UI, Snap = ns.db, ns.W, ns.UI, ns.Snap

section("Upgrade from the tabs")
check(db.window.w == 1052 and db.window.h == 620 and db.window.point == "TOP" and db.window.scale == 0.9, "a saved window gets room for the menu and keeps its place")
check(db.tab == "home" and db.sideMenu == true, "it opens on Home the first time")
db.window.w, db.tab = 1300, "ledger"
ns.db = nil; ns.InitDB()
check(db.window.w == 1300 and db.tab == "ledger", "only once")
db.tab = "home"

section("Side menu")
local tabs = UI.tabs
UI:Show()
check(#tabs.buttons == 0 and #tabs.sections == 6 and tabs:Current() == "home" and tabs:Section() == "home", "six sections, no tabs below the window")
check(tabs.nav.home.on and tabs.nav.home.mark:IsShown() and not tabs.nav.gold.on and not tabs.heading:IsShown(), "Home is marked and has no heading row")
mock.click(tabs.nav.characters)
check(tabs:Current() == "characters" and tabs.heading:GetText() == "Characters" and tabs.subs.rested:IsShown() and not tabs.subs.ledger:IsShown(), "a section opens its first page and shows its pages")
mock.click(tabs.subs.leveling)
check(tabs:Current() == "leveling" and tabs.subs.leveling.on and not tabs.subs.characters.on and tabs.nav.characters.on, "a page name opens the page")
do   -- en namnetikett utan siffra får hela raden, annars kapades "Characters"
  local pts = tabs.nav.characters.text._points
  check(pts[#pts][2] == tabs.nav.characters and pts[#pts][1] == "RIGHT", "a label without a count has the whole row")
end
mock.click(tabs.nav.crafting)
check(tabs:Current() == "cooldowns" and tabs.subs.recipes:IsShown() and tabs.heading:GetText() == "Crafting", "Crafting opens on Cooldowns")
mock.click(tabs.nav.characters)
check(tabs:Current() == "leveling", "a section reopens on the page last shown")
local want = { home = "home", overview = "gold", ledger = "gold", items = "items", history = "items", characters = "characters",
  rested = "characters", leveling = "characters", cooldowns = "crafting", sync = "settings", settings = "settings" }
for key, sec in pairs(want) do
  UI:ShowTab(key)
  check(tabs:Current() == key and tabs:Section() == sec, "the old key " .. key .. " opens under " .. sec)
end
local seen = {}
for _, s in ipairs(UI.sections) do
  for _, k in ipairs(s.pages) do seen[k] = (seen[k] or 0) + 1 end
  for _, k in ipairs(s.details or {}) do seen[k] = (seen[k] or 0) + 1 end
end
for _, p in ipairs(UI.pages) do check(seen[p.key] == 1, "page " .. p.key .. " is in exactly one section") end
check(UI.PageName("rested") == "Characters: Rested XP" and UI.PageName("cooldowns") == "Crafting: Cooldowns" and UI.PageName("home") == "Home", "names in Settings")

section("Themes")
UI:ShowTab("settings")
for _, key in ipairs(W.THEME_ORDER) do
  W.ApplyTheme(key, true)
  local t = W.Theme()
  local on, off = tabs.nav.settings, tabs.nav.gold
  check(on.bg._color[1] == t.rowSelected[1] and on.text._textColor[1] == t.title[1] and off.text._textColor[1] == t.text[1]
    and off.bg._color[4] == 0 and on.mark._color[2] == t.title[2], "the menu follows theme " .. key)
end
W.ApplyTheme(db.theme, true)
mock.enter(tabs.nav.gold)
check(tabs.nav.gold.bg._color[4] == 0.45, "hover")
mock.leave(tabs.nav.gold)

section("Home, nothing yet")
Snap.All(db, "gold")
db.snap.gold, db.snap.cd, db.snap.rested, db.snap.inv_mail, db.snap.inv_bags = {}, {}, {}, {}, {}
UI:ShowTab("home")
local h = tabs:Page("home")
check(h.guide:IsShown() and h.head:GetText() == "Welcome to Bylund Forever" and #h.model.guide == 7 and h.guide.lines == 7, "a new player gets the Getting started list")
do
  local g = h.model.guide
  check(not g[2].done and not g[3].done and not g[5].done and not g[6].done and h.guide.rows[2].when:GetText() == "", "nothing has been opened yet")
  db.snap.inv_bank = { ["Ann Alch"] = { items = {}, t = now } }
  h.Refresh()
  check(h.model.guide[2].done and h.guide.rows[2].when:GetText():find("Done", 1, true), "opening the bank ticks its step, also when it is empty")
  mock.click(h.guide.rows[7])
  check(tabs:Current() == "sync", "the accounts step opens Accounts")
  UI:ShowTab("home")
  local auc = Auctionator
  db.snap.inv_mail, db.snap.inv_ah = { A = { items = {}, t = now } }, { A = { items = {}, t = now } }
  _G.Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function() end } } }
  h.Refresh()
  check(h.model.guide == nil and not h.guide:IsShown(), "all read: the list goes away by itself")
  _G.Auctionator = auc
  db.snap.inv_mail, db.snap.inv_ah, db.snap.inv_bank = {}, {}, {}
  h.Refresh()
  check(h.guide:IsShown(), "still something left")
  mock.click(h.guideHide)
  h.Refresh()
  check(db.guide.hidden and not h.guide:IsShown(), "Hide puts it away")
end
check(#h.model.todo == 0 and h.head:GetText() == "Nothing to do right now" and h.none:GetText():find("Log in once", 1, true)
  and not h.list:IsShown() and not h.soon:IsShown() and h.gold:GetText() == "-", "an empty Home says how to start")
check(tabs.nav.crafting.badge == nil and not tabs.nav.crafting.pill:IsShown(), "no count in the menu")

section("Home, things to do")
now = ns.Now()
local function cd(name, class, cds)
  db.snap.cd[name] = { name = name, class = class, account = "aaaaaaaa", level = 60, updatedAt = now, t = now, cds = cds }
  db.snap.char[name] = { name = name, class = class, account = "aaaaaaaa", level = 60, t = now }
end
cd("Ann Alch", "MAGE", { ["alch-transmute"] = { expiresAt = now - 60, spellID = 17187, known = { 17187 } } })
cd("Tom Tailor", "PRIEST", { ["tail-mooncloth"] = { expiresAt = now + 7200, spellID = 18560 } })
cd("Stu Study", "DRUID", { ["legacy-dedicated-study"] = { expiresAt = 0, spellID = 1225469, maxed = false } })
db.snap.gold = { ["Ann Alch"] = { copper = 300 * G, t = now }, ["Tom Tailor"] = { copper = 50 * G, t = now } }
db.log.goldlog = db.log.goldlog or {}
db.snap.inv_mail = { ["Tom Tailor"] = { items = { [2589] = { n = 3, b = 1 } }, exp = now + 2 * 86400 + 60, t = now },
  ["Ann Alch"] = { items = { [2589] = { n = 3, b = 0 } }, exp = now - 3 * 86400, t = now } }
local realRested, realPrice = ns.RS.Store.Entries, ns.CD.Prices.ForEntry
local fulls = 1
ns.RS.Store.Entries = function(_, _, opts)
  local out = {}
  for i = 1, fulls do out[i] = { key = "Rest " .. i, char = { name = "Rest " .. i, class = "ROGUE", level = 40 + i }, full = true, remaining = 0 } end
  out[#out + 1] = { key = "Slow One", char = { name = "Slow One", level = 30 }, full = false, remaining = 3600 }
  return out
end
ns.CD.Prices.ForEntry = function(e)
  if e.def.essences then return { skillUp = true, list = {} } end
  local r = { spellID = 17187, profit = 14 * G }
  return { list = { r }, best = r, guess = false }
end
h.Refresh(); UI:UpdateStatus()
local t = h.model.todo
check(#t == 4 and h.head:GetText() == "4 things worth doing", "mail, two cooldowns and a rested character: " .. h.head:GetText())
check(t[1].kind == "mail" and t[1].detail == "4 items, the first in 2d 0h", "mail first, long gone mail left out: " .. tostring(t[1].detail))
check(t[2].title == "Transmute: Arcanite is ready" and t[2].detail == "about 14g00s profit" and t[2].who:find("Ann Alch", 1, true), "then the most profitable cooldown: " .. t[2].title .. " " .. tostring(t[2].detail))
check(t[3].title == "Dedicated Study is ready" and t[3].detail == "raises the lowest profession by 1", "Dedicated Study")
check(t[4].title == "Fully rested" and t[4].detail == "level 41, gains no more until played", "a rested character")
check(#h.model.soon == 2 and h.model.soon[1].title == "Fully rested" and h.model.soon[2].title == "Mooncloth" and h.soon:IsShown(), "coming up, soonest first")
check(h.gold:GetText() == "350g" and h.change:GetText():find("No change", 1, true), "gold card")
check(tabs.nav.crafting.badge == 2 and tabs.nav.crafting.count:GetText() == "2" and tabs.nav.crafting.pill:IsShown(), "the menu counts the ready cooldowns")
mock.click(h.list.rows[1])
check(tabs:Current() == "items" and db.itemsUI.loc == "mail", "mail opens the items in the mail")
UI:ShowTab("home"); mock.click(h.list.rows[2])
check(tabs:Current() == "cooldowns", "a cooldown opens Crafting")
UI:ShowTab("home"); mock.click(h.links.items)
check(tabs:Current() == "items" and db.itemsUI.loc == "all" and db.itemsUI.sort.key == "value", "the most valuable items")
UI:ShowTab("home"); mock.click(h.links.gold)
check(tabs:Current() == "overview", "where the gold came from")
UI:ShowTab("home")
ns.CD.Prices.ForEntry = function() local r = { spellID = 17187, profit = -5 }; return { list = { r }, best = r, guess = false } end
h.Refresh()
check(h.model.todo[2].title == "Dedicated Study is ready" or h.model.todo[3].detail == "no profit at today's prices", "a losing cooldown comes last and says so")
ns.CD.Prices.ForEntry = function() local r = { spellID = 17187, profit = 14 * G }; return { list = { r }, best = r, guess = true } end
h.Refresh()
check(h.model.todo[2].detail == nil and h.model.todo[2].title == "Transmute is ready", "unknown recipes: no recipe or profit is claimed")
ns.CD.Prices.ForEntry = function() return nil end
fulls = 5
h.Refresh()
t = h.model.todo[#h.model.todo]
check(#h.model.todo == 4 and t.title == "5 characters are fully rested" and t.detail == "and 2 more", "many rested characters share one row")
db.hidden["Ann Alch"] = true
db.tabsOff.rested = true
h.Refresh(); UI:UpdateStatus()
check(#h.model.todo == 2 and tabs.nav.crafting.badge == 1, "hidden characters and pages turned off are left out")
db.hidden["Ann Alch"], db.tabsOff.rested = nil, nil
ns.RS.Store.Entries, ns.CD.Prices.ForEntry = realRested, realPrice

section("Lockouts")
local LO = ns.Lockouts
do
  local saved = {}
  _G.GetNumSavedInstances = function() return #saved end
  _G.GetSavedInstanceInfo = function(i) return unpack(saved[i], 1, 14) end
  local asked = 0
  _G.RequestRaidInfo = function() asked = asked + 1 end
  check(LO.Of(db, ns.PlayerKey(), now) == nil, "not read before the game answers")
  mock.fire("UPDATE_INSTANCE_INFO"); run(2)
  check(LO.Of(db, ns.PlayerKey(), ns.Now()) and #LO.Of(db, ns.PlayerKey(), ns.Now()) == 0, "no lockouts: read, and free")
  saved = { { "Molten Core", 7, 3 * 86400, 1, true, false, 0, true, 40, "40 Player", 10, 8, false, 409 },
    { "Old Raid", 8, 0, 1, false, false, 0, true, 40, "40 Player", 5, 5, false, 1 } }
  run(8); asked = 0
  mock.fire("BOSS_KILL"); run(6)
  check(asked == 1, "a boss kill asks the game for the list")
  mock.fire("UPDATE_INSTANCE_INFO"); run(2)
  local mine = LO.Of(db, ns.PlayerKey(), ns.Now())
  check(#mine == 1 and mine[1].name == "Molten Core" and LO.Progress(mine[1]) == "8/10" and mine[1].raid and mine[1].id == 409, "a lockout is read, an old one is not")
  saved[2][6] = true   -- förlängt: gäller fast "locked" är false
  saved[2][3] = 86400
  mock.fire("UPDATE_INSTANCE_INFO"); run(2)
  check(#LO.Of(db, ns.PlayerKey(), ns.Now()) == 2, "an extended lockout counts")
  saved[2][6], saved[2][3] = false, 0
  do
    local out, old = {}, ns.Print
    ns.Print = function(m) out[#out + 1] = m end
    SlashCmdList.BYLUNDFOREVER("raids"); run(3)
    ns.Print = old
    check(#out == 3 and out[1]:find("lists 2", 1, true) and out[3]:find("Old Raid", 1, true) and out[3]:find("locked false", 1, true), "/bf raids prints the game's own list: " .. tostring(out[3]))
  end
  local t0 = Snap.Get(db, "lock", ns.PlayerKey()).t
  mock.fire("UPDATE_INSTANCE_INFO"); run(2)
  check(Snap.Get(db, "lock", ns.PlayerKey()).t == t0, "the same lockout is not saved again")
  local tricky = { list = { { name = "A, b: c|d", diff = "x;y", exp = 5000, kills = 1, total = 2, raid = true, id = 3 }, { name = "Plain", exp = 6000 } } }
  local ds, key, back = Snap.Parse(Snap.Line("lock", "A One", { t = 9, list = tricky.list }))
  check(ds == "lock" and key == "A One" and #back.list == 2 and back.list[1].name == "A, b: c|d" and back.list[1].diff == "x;y" and back.list[1].kills == 1
    and back.list[2].total == nil and back.list[2].raid == false, "lockouts travel to the other accounts")
  check(#LO.Decode("").list == 0, "an empty list too")
  Snap.Put(db, "lock", "Ann Alch", { list = { { name = "Molten Core", diff = "40 Player", exp = ns.Now() + 3 * 86400, kills = 10, total = 10, raid = true } } }, ns.Now())
  Snap.Put(db, "lock", "Tom Tailor", { list = { { name = "Molten Core", diff = "40 Player", exp = ns.Now() - 5, kills = 10, total = 10, raid = true } } }, ns.Now())
  local rows, info = LO.Raids(db, ns.Now(), 60)
  check(#rows == 1 and #rows[1].saved == 2 and #rows[1].free == 1 and rows[1].free[1] == "Tom Tailor", "one row per raid; a lockout that ran out leaves the character free")
  check(info.max == 3 and info.read == 2 and info.unread[1] == "Stu Study", "who has not been read")
  h.Refresh()
  local row = h.locks.rows[1]
  check(h.locks:IsShown() and row.title:GetText() == "Molten Core" and row.who:GetText():find("Ann Alch", 1, true) and row.extra:GetText():find("1 can go", 1, true)
    and h.locks.note:GetText():find("1 character not read", 1, true), "Home: " .. tostring(row.who:GetText()))
  mock.enter(row); mock.leave(row)
  db.snap.lock = {}
  h.Refresh()
  check(h.locks:IsShown() and h.locks.empty:GetText() == ns.L.HOME_LOCK_UNREAD and not row:IsShown(), "nothing read yet: says how")
end


section("A section with every page off")
db.tabsOff.items, db.tabsOff.history, db.tabsOff.ledger = true, true, true
UI.frame, UI.tabs = nil, nil
UI:Show()
check(UI.tabs.nav.items == nil and UI.tabs.nav.gold and UI.tabs.subs.overview == nil and #UI.tabs.sections == 5, "the section goes; one page left shows no page names")
check(not UI.tabs:Page("home").itemsPanel:IsShown(), "Home hides the items card")
UI:ShowTab("items")
check(UI.tabs:Current() == "home", "asking for a page that is off opens Home")

section("EllesmereUI")
local fonts, shells = 0, 0
W.ActivateEllesmere({ Font = function() fonts = fonts + 1 end, Button = function() end, Checkbox = function() end, EditBox = function() end,
  Shell = function() shells = shells + 1 end, CloseButton = function() end, Tab = function() end,
  GetPanelColor = function() return 0.1, 0.1, 0.1, 0.9 end, GetAccentColor = function() return 0, 0.8, 0.6 end })
UI:ShowTab("overview")
local nav = UI.tabs.nav
check(W.SkinName() == "eui" and W.SkinErrors == nil and fonts > 0 and shells > 0, "the look is on without painter errors: " .. tostring(W.SkinLastError))
check(nav.gold.mark._color[2] == 0.8 and nav.gold.text._textColor[2] == 0.8 and nav.home.text._textColor[1] == 0.92
  and UI.tabs.menu._bdinfo.edgeFile == W.WHITE, "the menu is flat with EllesmereUI's accent")

io.write(("\nhome: %d passed, %d failed\n"):format(PASSED, FAILED))
return FAILED == 0
