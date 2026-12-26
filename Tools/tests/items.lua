-- Tester för M5: Inventory (väskor, bank, post, egna auktioner), Prices (Auctionator, annars handlarpris),
-- Items-fliken, värdet på Overview och Characters, och varningen för brev som går ut.
-- Körs efter boot.lua med inloggning och INV_APIS (run.py). GAME (global) styr vad spelet svarar.
local Store, Snap, W, L, Inv, Prices = ns.Store, ns.Snap, ns.W, ns.L, ns.Inventory, ns.Prices
local db = ns.db
local me = ns.PlayerKey()
local function rec(loc, key) return Snap.Get(db, "inv_" .. loc, key or me) end
local function byId(rows) local t = {}; for _, r in ipairs(rows) do t[r.item] = r end; return t end

bf.money = 50000
mock.fire("PLAYER_MONEY")

section("Prices")
GAME.prices[2589] = 50
local p, src = Prices.Of(2589)
check(p == 50 and src == "ah", "Auctionator's price first")
p, src = Prices.Of(100)
check(p == 1 and src == "vendor", "otherwise what a vendor pays: " .. tostring(p))
GAME.prices[2589] = 70
check(Prices.Of(2589) == 50, "prices are remembered for a while")
mock.fire("AUCTION_HOUSE_CLOSED")
check(Prices.Of(2589) == 70, "and read again after an auction house visit")
GAME.prices[2589] = 50
Prices.Clear()
check(Prices.Of(nil) == nil and Prices.HasAuctionator(), "no item, no price")

section("Bags")
GAME.containers[0] = { { itemID = 2589, stackCount = 20 }, { itemID = 2589, stackCount = 5, isBound = true }, { itemID = 100, stackCount = 1 } }
GAME.containers[1] = { { itemID = 2589, stackCount = 10 }, false, { itemID = 2770, stackCount = 4 } }
run(8)
local b = rec("bags")
check(b and b.items[2589].n == 30 and b.items[2589].b == 5 and b.items[100].n == 1 and b.items[2770].n == 4, "bags are read at login, stacks added up")
local t0 = b.t
mock.fire("BAG_UPDATE_DELAYED"); run(3)
check(rec("bags").t == t0, "an unchanged bag does not get a new time")
GAME.containers[1][2] = { itemID = 101, stackCount = 2 }
mock.fire("BAG_UPDATE_DELAYED"); run(3)
check(rec("bags").items[101].n == 2 and rec("bags").t > t0, "a change is saved")

section("Bank, mail, auctions")
GAME.containers[6] = { { itemID = 2589, stackCount = 100 } }
GAME.containers[7] = { { itemID = 3000, stackCount = 1, isBound = true } }
mock.fire("BAG_UPDATE_DELAYED"); run(3)
check(rec("bank") == nil, "the bank is only read while it is open")
mock.fire("BANKFRAME_OPENED"); run(1)
check(rec("bank").items[2589].n == 100 and rec("bank").items[3000].b == 1, "bank tabs")
mock.fire("BANKFRAME_CLOSED")
GAME.containers[6] = {}
mock.fire("BAG_UPDATE_DELAYED"); run(3)
check(rec("bank").items[2589].n == 100, "a closed bank keeps what was last seen")

GAME.inbox = {
  { days = 2.5, items = { { 2770, 12 }, { 2589, 3 } } },
  { days = 20, items = { { 2770, 8 } } },
  { days = 1, cod = 500, items = { { 9999, 1 } } },
  { days = 0.5, items = {} },
}
mock.fire("MAIL_SHOW"); mock.fire("MAIL_INBOX_UPDATE"); run(2)
local m = rec("mail")
check(m.items[2770].n == 20 and m.items[2589].n == 3 and m.items[9999] == nil, "mail attachments, not cash on delivery")
check(m.exp and math.abs(m.exp - (mock.now() + 2.5 * 86400)) < 3700, "the first letter with items sets when the mail expires")
mock.fire("MAIL_CLOSED")

GAME.auctions = { { itemKey = { itemID = 2589 }, quantity = 40, status = 0 }, { itemKey = { itemID = 2770 }, quantity = 5, status = 1 } }
mock.fire("AUCTION_HOUSE_SHOW"); run(2)
check(GAME.queried == 1, "own auctions are asked for once per visit")
mock.fire("OWNED_AUCTIONS_UPDATED"); run(2)
check(rec("ah").items[2589].n == 40 and rec("ah").items[2770] == nil, "auctions still up count, sold ones do not")
mock.fire("AUCTION_HOUSE_CLOSED")

section("Rows and value")
Snap.Merge(db, "char", "Bylund Mage", { name = "Bylund Mage", class = "MAGE", account = "bbbbbbbb", accountLabel = "Second", t = mock.now() })
Snap.Merge(db, "inv_bags", "Bylund Mage", { items = { [2589] = { n = 7, b = 0 }, [4000] = { n = 1, b = 0 } }, t = mock.now() })
local rows = byId(Inv.Rows(db))
local r = rows[2589]
check(r.total == 185 and r.free == 180 and r.bound == 5 and r.by.bags == 42 and r.by.bank == 100 and r.by.mail == 3 and r.by.ah == 40,
  "one row per item across places: total " .. tostring(r.total))
check(r.holders[me] == 178 and r.holders["Bylund Mage"] == 7 and r.unit == 50 and r.value == 180 * 50, "holders, and bound ones are worth nothing")
check(rows[3000].value == 0 and rows[3000].total == 1, "a soulbound item has no value")
check(#Inv.Rows(db, { loc = "mail" }) == 2 and #Inv.Rows(db, { scope = { account = "bbbbbbbb" } }) == 2
  and #Inv.Rows(db, { scope = { key = me }, loc = "ah" }) == 1, "filter on place and account")
local nameOf = function(id) return "Item " .. id end
check(#Inv.Rows(db, { search = "ITEM 27", nameOf = nameOf }) == 1 and #Inv.Rows(db, { search = "4000", nameOf = nameOf }) == 1, "search by name or id")
local sum, n = Inv.Value(db)
local expect = 0
for _, row in pairs(rows) do expect = expect + row.value end
check(sum == expect and n == 6 and sum > 9000, "total value: " .. tostring(sum))
local ds, key, back = Snap.Parse(Snap.Line("inv_mail", me, rec("mail")))
check(ds == "inv_mail" and key == me and back.items[2770].n == 20 and back.exp == rec("mail").exp, "mail snapshot round trip")
ds, key, back = Snap.Parse(Snap.Line("inv_bags", me, rec("bags")))
check(back.items[2589].n == 30 and back.items[2589].b == 5 and back.items[100].b == 0, "bag snapshot round trip keeps bound counts")
check(Inv.Decode("x") == nil and Inv.Decode("|12:a") == nil and next(Inv.Decode("|").items) == nil, "bad payloads are refused, an empty one is fine")

section("Expiring mail")
local list = Inv.Expiring(db, mock.now())
check(#list == 1 and list[1].key == me, "mail expiring within three days")
Snap.Merge(db, "inv_mail", "Bylund Mage", { items = { [1] = { n = 1, b = 0 } }, exp = mock.now() - 10, t = mock.now() })
list = Inv.Expiring(db, mock.now())
check(#list == 2 and list[1].key == "Bylund Mage", "soonest first, other accounts too")
check(Inv.WarnMail() == 2 and mock.lastPrint():find("Bylund Mage (may already be gone)", 1, true) and mock.lastPrint():find(me .. " in ", 1, true),
  "chat warning: " .. tostring(mock.lastPrint()))
db.settings.mailWarn = false
check(Inv.WarnMail() == 0, "the warning can be turned off")
db.settings.mailWarn = true
check(#Inv.Expiring(db, mock.now() - 10 * 86400) == 0, "nothing to warn about when there is time left")

section("Items tab")
sum, n = Inv.Value(db)
ns.UI:ShowTab("items")
local ip = ns.UI.tabs:Page("items")
check(ns.UI.tabs:Current() == "items" and #ip.model.rows == n and n == 7 and ip.model.value == sum, "the list shows every item")
check(ip.summary:GetText():find("7 different items", 1, true) and not ip.summary:GetText():find("Auctionator", 1, true), "summary: " .. tostring(ip.summary:GetText()))
local first = ip.list.last.entries[1]
check(first.item == 2589, "most valuable first")
do
  _G.ITEM_QUALITY_COLORS = { [3] = { hex = "|cff0070dd" } }
  C_Item.GetItemQualityByID = function() return 3 end
  ip.Refresh()
  local r = ip.list.rows[1]
  check(r.cells[1]:GetText():find("|cff0070dd", 1, true) and r.cells[2]:GetText():find(ns.UI_Items.Holders(first)[1].key, 1, true) and r.icon ~= nil,
    "a row has the quality's colour, and who has it: " .. tostring(r.cells[2]:GetText()))
end
db.itemsUI.loc = "bank"
ip.Refresh()
check(#ip.model.rows == 2, "place filter")
db.itemsUI.loc = "all"
mock.typeText(ip.search, "item 40"); run(1)
check(#ip.model.rows == 1 and ip.model.rows[1].item == 4000, "search box")
mock.typeText(ip.search, ""); run(1)
db.itemsUI.account = "gone"
ip.Refresh()
check(db.itemsUI.account == "all" and #ip.account.options == 3, "account list; an unknown account falls back to all")

section("Who has it, in the game's tooltips")
do
  local T = ns.ItemTip
  local function lines(id)
    GameTooltip:ClearLines()
    GAME.onItem(GameTooltip, { id = id })
    return GameTooltip
  end
  check(T.hooked and type(GAME.onItem) == "function", "hooked into item tooltips")
  local realSnap = db.snap
  db.snap = setmetatable({ inv_bags = { [me] = { items = { [50] = { n = 3, b = 0 } } }, ["Zed One"] = { items = { [50] = { n = 30, b = 5 } } } },
    inv_bank = { ["Zed One"] = { items = { [50] = { n = 5, b = 0 } } } } }, { __index = realSnap })
  T.Clear()
  local list, total = T.Holders(db, 50)
  check(#list == 2 and total == 43 and list[1].key == me and list[2].n == 40, "yourself first, then who has most")
  check(T.Text(list[2]):find("40", 1, true) and T.Text(list[2]):find("bags 35, bank 5", 1, true) and T.Text(list[1]):find("(bags)", 1, true), "where: " .. T.Text(list[2]))
  local calls = 0
  local fake = { AddLine = function() calls = calls + 1 end, AddDoubleLine = function() calls = calls + 1 end }
  check(T.Add(fake, 50) == 2 and calls == 4, "a blank line, two characters and the total: " .. calls)
  calls = 0
  check(T.Add(fake, 51) == 0 and T.Add(fake, 6948) == 0 and calls == 0, "nothing for an item nobody has, or the Hearthstone")
  db.snap.inv_bags = {}
  for i = 1, 12 do db.snap.inv_bags["Char " .. i] = { items = { [50] = { n = i, b = 0 } } } end
  ns:Fire("DataChanged")
  calls = 0
  check(T.Add(fake, 50) == 13 and calls == 11, "a change is picked up; a long list is cut: " .. calls)
  ns.UI:ShowTab("settings")
  local box = ns.UI.tabs:Page("settings").checks.itemTip
  mock.click(box)
  calls = 0
  check(db.settings.itemTip == false and T.Add(fake, 50) == 0 and calls == 0, "Settings turns it off")
  mock.click(box)
  check(db.settings.itemTip == true and T.Add(fake, 50) == 13, "and on again")
  local other = {}
  lines(50)
  local bad = pcall(GAME.onItem, other, { id = 50 })
  check(bad, "other tooltips are left alone")
  db.snap = realSnap
  T.Clear()
end

section("Value elsewhere")
ns.UI:ShowTab("overview")
local ov = ns.UI.tabs:Page("overview")
check(ov.model.items == sum and ov.cards.total.sub:GetText():find("items worth", 1, true), "Overview: " .. tostring(ov.cards.total.sub:GetText()))
ns.UI:ShowTab("characters")
local cp = ns.UI.tabs:Page("characters")
check(cp.total:GetText():find("items worth", 1, true), "Characters total: " .. tostring(cp.total:GetText()))
ns.UI:ShowTab("reminders")
local sp = ns.UI.tabs:Page("reminders")
mock.click(sp.checks.mailWarn)
check(db.settings.mailWarn == false, "setting for the mail warning")

section("Forget")
ns.Forget.Character("Bylund Mage")
check(rec("bags", "Bylund Mage") == nil and rec("mail", "Bylund Mage") == nil, "forgetting a character removes its items")

section("Item history")
do
  local IH, Log = ns.ItemHistory, ns.Log
  check(IH.Pack({ [2589] = 50, [4000] = 7 }) == "2589.50/4000.7" and IH.Unpack("2589.50/4000.7", true)[4000] == 7
    and IH.Unpack("aaaa.5/bbbb.9").bbbb == 9, "point text round trip")
  Prices.Clear()
  local snap = IH.Snapshot(db)
  local nPrices = 0
  for _ in pairs(snap.prices) do nPrices = nPrices + 1 end
  local accounts = IH.Accounts(db)
  local vsum = 0
  for _, v in pairs(snap.values) do vsum = vsum + v end
  check(snap.prices[2589] == GAME.prices[2589] and nPrices >= 1 and #accounts >= 1 and vsum == (Inv.Value(db)),
    "today's state: auction prices of what you hold, and each account's item value: " .. nPrices .. " " .. vsum)
  local limit = IH.LIMIT
  IH.LIMIT = 1
  local one = IH.Snapshot(db)
  local nOne = 0
  for _ in pairs(one.prices) do nOne = nOne + 1 end
  IH.LIMIT = limit
  check(nOne == 1 and one.prices[ip.list.last.entries[1].item] ~= nil, "only the most valuable items are followed")

  local d, t0 = {}, 1800000000
  local s1 = { prices = { [10] = 100, [20] = 2000 }, values = { aaaa = 5000, bbbb = 1000 } }
  local e1 = IH.Record(d, "A One", s1, t0)
  local _, why1 = IH.Record(d, "A One", s1, t0 + 60)
  local _, why2 = IH.Record(d, "B Two", s1, t0 + 7200)
  check(e1 and e1.p == "10.100/20.2000" and e1.v == "aaaa.5000/bbbb.1000" and why1 == "recent" and why2 == "same",
    "the first point holds every price, then nothing while they stand still")
  local s2 = { prices = { [10] = 150, [20] = 2000, [30] = 9 }, values = { aaaa = 6000, bbbb = 1000 } }
  local _, why3 = IH.Record(d, "B Two", { prices = s2.prices, values = s2.values, minAge = 3 }, t0 + 7200)
  local e2 = IH.Record(d, "B Two", s2, t0 + 7200)
  check(why3 == "stale" and e2 and e2.p == "10.150/30.9" and e2.s == 1, "later points hold only the prices that changed: " .. tostring(e2 and e2.p))
  local _, why4 = IH.Record(d, "A One", { prices = {}, values = {} }, t0 + 9 * 3600)
  local e3 = IH.Record(d, "A One", { prices = s2.prices, values = { aaaa = 7000, bbbb = 1000 } }, t0 + 7200 + 86400)
  check(why4 == "no prices" and e3 and e3.p == "" and e3.v == "aaaa.7000/bbbb.1000", "unchanged prices: one point a day, for the item value")
  local now = t0 + 10 * 86400
  local ps = IH.PriceSeries(d, 10, t0 - 86400, now)
  check(#ps == 4 and ps[1][1] == t0 and ps[1][2] == 100 and ps[2][2] == 150 and ps[3][2] == 150 and ps[4][1] == now,
    "an item's price over time, drawn up to now")
  local p20 = IH.PriceSeries(d, 20, t0 + 5 * 86400, now)
  check(#p20 == 2 and p20[1][1] == t0 + 5 * 86400 and p20[1][2] == 2000 and #IH.PriceSeries(d, 99, t0, now) == 0,
    "an unchanged item keeps its price; an unknown item has no line")
  local va, vall = IH.ValueSeries(d, "aaaa", t0 - 86400, now), IH.ValueSeries(d, nil, t0 - 86400, now)
  check(va[1][2] == 5000 and va[2][2] == 6000 and va[3][2] == 7000 and vall[1][2] == 6000 and vall[3][2] == 8000
    and #IH.ValueSeries(d, "cccc", t0, now) == 0, "item value over time: one account and all together")
  check(IH.PeriodStart(d, "all", now) == t0 and IH.PeriodStart(d, "30d", now) == now - 30 * 86400, "periods")
  local ds, key, back = Log.Parse(Log.Line("itemhist", "A One", e1))
  local other = {}
  check(ds == "itemhist" and key == "A One" and back.p == e1.p and back.v == e1.v and Log.Insert(other, "itemhist", key, back, t0 + 100)
    and IH.Timeline(other)[1].p[20] == 2000, "points travel to the other accounts: " .. Log.Line("itemhist", "A One", e1))

  -- i spelet: punkten sparas efter AH, Items-fliken ritar föremålets pris, Overview värdet
  run(3700)
  GAME.prices[2589] = GAME.prices[2589] + 5
  Prices.Clear()
  local before = #IH.Timeline(db)
  local saved = IH.Check("test")
  check(saved and #IH.Timeline(db) == before + 1 and IH.Unpack(saved.p, true)[2589] == GAME.prices[2589], "a new price after a scan saves a point")
  ns.UI:ShowTab("items")
  ip.Refresh()
  check(not ip.chart:IsShown() and ip.selected == nil, "no graph until an item is chosen")
  local row = byId(ip.list.last.entries)[2589]
  ip.list.onClick(row, "LeftButton")
  check(ip.selected == 2589 and ip.chart:IsShown() and #ip.points >= 1 and ip.points[#ip.points][2] == GAME.prices[2589]
    and ip.chartTitle:GetText():find("price each over time", 1, true), "click an item: its price graph: " .. tostring(ip.chartTitle:GetText()))
  ip.list.onClick(row, "LeftButton")
  check(ip.selected == nil and not ip.chart:IsShown(), "click it again: the graph closes")
  db.overview.account, db.overview.char, db.overview.perAccount, db.overview.items = "all", nil, false, false
  ns.UI:ShowTab("overview")
  local op = ns.UI.tabs:Page("overview")
  op.Refresh()
  check(#op.model.series == 1, "Overview: gold only by default")
  db.overview.items = true
  op.Refresh()
  local line = op.model.series[2]
  check(line and line.label == L.OV_ITEMS_LINE and line.points[#line.points][2] == (Inv.Value(db)), "Overview: item value as a second line")
  db.overview.items = false
  op.Refresh()
end

io.write(("\nitems: %d passed, %d failed\n"):format(PASSED, FAILED))
return FAILED == 0
