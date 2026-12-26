-- Tester för M4: Ledger (tolkning av guldändringar via spelets händelser och hookar, loot-hinken, urval, summor,
-- per föremål), Ledger-fliken och korten på Overview. Körs efter boot.lua med inloggning och LEDGER_APIS (run.py),
-- som lägger upp de spel-API:er ledgern hookar. GAME (global) styr vad de svarar.
local Store, Snap, Log, W, L, Ledger = ns.Store, ns.Snap, ns.Log, ns.W, ns.L, ns.Ledger
local db = ns.db
local me = ns.PlayerKey()
local G = 10000

local function pay(delta) bf.money = bf.money + delta; mock.fire("PLAYER_MONEY") end
local function entries() return Log.List(db, "ledger", me) end
local function last(back) local l = entries(); return l[#l - (back or 0)] or {} end
local function is(e, t)
  for k, v in pairs(t) do if e[k] ~= v then return false end end
  return true
end
local function show(e) return ("%s %s item=%s qty=%s who=%s name=%s"):format(tostring(e.type), tostring(e.copper), tostring(e.item), tostring(e.qty), tostring(e.who), tostring(e.name)) end

run(5)
bf.money = 100 * G
mock.fire("PLAYER_MONEY")
check(#entries() == 0, "the first reading only sets the starting point")

section("Vendor")
GAME.npc = { "Vendor", "Bob" }
mock.fire("MERCHANT_SHOW")
GAME.merchant[3], GAME.stack = 2589, 5
BuyMerchantItem(3, 2)
pay(-500)
check(is(last(), { type = "VB", copper = -500, item = 2589, qty = 10, who = "Vendor Bob" }), "buying from a vendor: " .. show(last()))
GAME.bags[102] = { itemID = 100, stackCount = 3 }
C_Container.UseContainerItem(1, 2)
pay(3)
check(is(last(), { type = "VS", copper = 3, item = 100, qty = 3 }), "selling one stack: " .. show(last()))
GAME.bags[103] = { itemID = 101, stackCount = 1 }
GAME.bags[104] = { itemID = 102, stackCount = 2 }
C_Container.UseContainerItem(1, 3); C_Container.UseContainerItem(1, 4)
local n = #entries()
pay(8)
check(#entries() == n + 2 and is(last(1), { type = "VS", copper = 2, item = 101 }) and is(last(), { type = "VS", copper = 6, item = 102, qty = 2 }),
  "two stacks paid in one event become two entries: " .. show(last(1)) .. " / " .. show(last()))
GAME.bags[105] = { itemID = 103, stackCount = 1, hasNoValue = true }
C_Container.UseContainerItem(1, 5)
RepairAllItems()
pay(-700)
check(is(last(), { type = "RP", copper = -700 }), "repair all: " .. show(last()))
GAME.canRepair = true
pay(-50)
check(last().type == "RP", "money leaving at a repair vendor without a purchase is a repair")
GAME.canRepair = false
pay(-60)
check(is(last(), { type = "VB", copper = -60 }) and last().item == nil, "an unknown purchase has no item")
mock.fire("MERCHANT_CLOSED"); run(6)

section("Mail")
Snap.Merge(db, "char", "Bylund Mage", { name = "Bylund Mage", class = "MAGE", account = "bbbbbbbb", accountLabel = "Second", t = mock.now() })
mock.fire("MAIL_SHOW")
GAME.ids["Linen Cloth"] = 2589
GAME.inbox[1] = { sender = "Auction House", subject = "Auction successful: Linen Cloth", money = 9500, invoice = "seller", itemName = "Linen Cloth", buyer = "Some Buyer", count = 20 }
TakeInboxMoney(1)
pay(9500)
check(is(last(), { type = "AS", copper = 9500, item = 2589, qty = 20, who = "Some Buyer" }) and last().name == nil, "auction sale from the invoice: " .. show(last()))
GAME.inbox[1] = { sender = "Auction House", subject = "x", money = 1200, invoice = "seller", itemName = "Odd, Thing", buyer = "B" }
AutoLootMailItem(1)
pay(1200)
check(is(last(), { type = "AS", copper = 1200, name = "Odd, Thing" }) and last().item == nil, "an item the client cannot look up keeps its name: " .. show(last()))
GAME.inbox[2] = { sender = "Auction House", subject = "Outbid on Copper Bar", money = 300 }
AutoLootMailItem(2)
pay(300)
check(is(last(), { type = "AR", copper = 300, name = "Copper Bar" }), "outbid refund: " .. show(last()))
GAME.inbox[3] = { sender = "Bylund-Mage", subject = "gold", money = 5 * G }
GAME.inbox[4] = { sender = "Some Guy", subject = "thanks", money = 2 * G }
TakeInboxMoney(3); TakeInboxMoney(4)
pay(2 * G)
check(is(last(), { type = "MI", copper = 2 * G, who = "Some Guy" }), "the payment is matched to the letter with that amount: " .. show(last()))
pay(5 * G)
check(is(last(), { type = "XI", copper = 5 * G, who = "Bylund-Mage" }), "gold from an own character is a transfer: " .. show(last()))
GAME.inbox[5] = { sender = "Nobody", money = 0 }
TakeInboxMoney(5)
check(#Ledger.ctx.pending.mailTake == 0, "a letter without money is not waited for")
GAME.sendMoney = 2 * G
SendMail("Bylund-Mage", "s", "b")
n = #entries()
pay(-2 * G - 30)
check(#entries() == n + 2 and is(last(1), { type = "XO", copper = -2 * G, who = "Bylund Mage" }) and is(last(), { type = "MO", copper = -30 }),
  "gold mailed to an own character: transfer plus postage: " .. show(last(1)) .. " / " .. show(last()))
GAME.sendMoney = 0
SendMail("Some Guy", "s", "b")
pay(-30)
check(is(last(), { type = "MO", copper = -30, who = "Some Guy" }), "postage only: " .. show(last()))
run(10)
pay(-400)
check(is(last(), { type = "MO", copper = -400 }) and last().who == nil, "cash on delivery")
mock.fire("MAIL_CLOSED"); run(6)

section("Auction house")
mock.fire("AUCTION_HOUSE_SHOW")
C_AuctionHouse.PostCommodity({ id = 2589 }, 2, 20, 100)
pay(-150)
check(is(last(), { type = "AD", copper = -150, item = 2589, qty = 20 }), "deposit when posting: " .. show(last()))
C_AuctionHouse.ConfirmCommoditiesPurchase(2770, 40)
pay(-4000)
check(is(last(), { type = "AB", copper = -4000, item = 2770, qty = 40 }), "commodity purchase: " .. show(last()))
C_AuctionHouse.PlaceBid(5, 2500); C_AuctionHouse.PlaceBid(6, 900)
pay(-900)
check(is(last(), { type = "AB", copper = -900, item = 1006 }), "bids are matched on the amount: " .. show(last()))
pay(-2500)
check(is(last(), { type = "AB", copper = -2500, item = 1005 }), "the other bid: " .. show(last()))
pay(-123)
check(is(last(), { type = "AB", copper = -123 }) and last().item == nil, "a purchase the addon did not see has no item")
mock.fire("AUCTION_HOUSE_CLOSED"); run(6)

section("Trainer, flight, quest, trade, other")
mock.fire("TRAINER_SHOW"); pay(-1000); mock.fire("TRAINER_CLOSED")
check(is(last(), { type = "TR", copper = -1000 }), "training")
run(6)
mock.fire("TAXIMAP_OPENED"); mock.fire("TAXIMAP_CLOSED"); run(1)
pay(-110)
check(is(last(), { type = "FL", copper = -110 }), "flight (paid just after the map closes)")
run(10)
mock.fire("QUEST_TURNED_IN", 123, 500, 800)
pay(800)
check(is(last(), { type = "QR", copper = 800 }), "quest reward")
run(10)
GAME.npc = { "Some", "Trader" }
mock.fire("TRADE_SHOW")
GAME.tradeGet = 5000
mock.fire("TRADE_MONEY_CHANGED"); mock.fire("TRADE_ACCEPT_UPDATE", 1, 1); mock.fire("TRADE_CLOSED")
pay(5000)
check(is(last(), { type = "TI", copper = 5000, who = "Some Trader" }), "gold received in a trade: " .. show(last()))
run(10)
GAME.tradeGet = 0
mock.fire("TRADE_SHOW"); mock.fire("TRADE_CLOSED")
pay(-77)
check(is(last(), { type = "OO", copper = -77 }), "a cancelled trade is forgotten; unexplained spending is Other")
pay(10); run(2)
check(is(last(), { type = "OI", copper = 10 }), "unexplained income is Other")
run(10)

section("Loot")
n = #entries()
mock.fire("CHAT_MSG_MONEY", "You loot 25 Copper"); pay(25)
mock.fire("LOOT_OPENED"); pay(30)
check(#entries() == n and db.lootBucket.copper == 55 and db.lootBucket.key == me, "looted gold is collected, not written per kill")
local rows = Ledger.Rows(db, { group = "loot" })
check(#rows == 1 and rows[1].pending and rows[1].e.copper == 55, "the bucket shows as a row meanwhile")
local started = db.lootBucket.t
run(16 * 60)
check(#entries() == n + 1 and is(last(), { type = "LT", copper = 55, t = started }) and db.lootBucket == nil, "after 15 minutes it becomes one entry: " .. show(last()))
mock.fire("CHAT_MSG_MONEY"); pay(40)
mock.fire("PLAYER_LOGOUT")
check(is(last(), { type = "LT", copper = 40 }) and db.lootBucket == nil, "logging out writes what is in the bucket")

section("Rows, totals, per item")
rows = Ledger.Rows(db)
check(#rows == #entries() and rows[1].e.t >= rows[#rows].e.t, "all rows, newest first")
check(#Ledger.Rows(db, { group = "ah" }) == 8 and #Ledger.Rows(db, { group = "transfer" }) == 2 and #Ledger.Rows(db, { group = "vendor" }) == 7, "filter on group")
check(#Ledger.Rows(db, { search = "copper bar" }) == 1 and #Ledger.Rows(db, { search = "SOME GUY" }) == 2 and #Ledger.Rows(db, { search = "item 2589" }) == 3, "search on item and name")
check(#Ledger.Rows(db, { scope = { account = "bbbbbbbb" } }) == 0 and #Ledger.Rows(db, { scope = { key = me } }) == #rows
  and #Ledger.Rows(db, { from = mock.now() + 10 }) == 0, "scope and period")
local t = Ledger.Totals(rows)
local income, spending = 0, 0
for _, e in ipairs(entries()) do
  if e.type ~= "XI" and e.type ~= "XO" then
    if e.copper > 0 then income = income + e.copper else spending = spending - e.copper end
  end
end
check(t.income == income and t.spending == spending and t.net == income - spending and t.moved == 5 * G, "totals leave transfers out: moved " .. t.moved)
check(t.byGroup.ah.income == 9500 + 1200 + 300 and t.byGroup.ah.spending == 150 + 4000 + 900 + 2500 + 123 and t.byGroup.transfer == nil, "totals per group")
local items = {}
for _, it in ipairs(Ledger.PerItem(rows)) do items[it.id] = it end
check(items.i2589.sold == 20 and items.i2589.earned == 9500 and items.i2589.bought == 10 and items.i2589.spent == 650 and items.i2589.net == 8850,
  "per item: sold, bought and the deposit as a cost")
check(items["nOdd, Thing"].earned == 1200 and items.i2770.bought == 40 and items.i2770.net == -4000, "per item: by name when the id is unknown")
local line = Log.Line("ledger", me, entries()[#entries() - 20] or entries()[1])
local odd
for _, e in ipairs(entries()) do if e.name == "Odd, Thing" then odd = e end end
local ds, key, back = Log.Parse(Log.Line("ledger", me, odd))
check(ds == "ledger" and key == me and back.type == "AS" and back.copper == 1200 and back.name == "Odd, Thing" and back.who == "B" and back.item == nil,
  "entry round trip keeps commas in names")

section("Ledger tab")
ns.UI:ShowTab("ledger")
local lp = ns.UI.tabs:Page("ledger")
check(ns.UI.tabs:Current() == "ledger" and #lp.model.rows == #rows, "the list shows every entry")
check(lp.summary:GetText():find("Income", 1, true) and lp.summary:GetText():find("moved between your own characters 5g", 1, true), "summary line: " .. tostring(lp.summary:GetText()))
db.ledgerUI.group = "ah"
lp.Refresh()
check(#lp.model.rows == 8, "group filter")
check(lp.list.rows[1].icon ~= nil and lp.list.rows[1].cells[2]:GetText() ~= "", "each row has an icon and says what it was")
ns.UI:ShowTab("byitem")
local bi = ns.UI.tabs:Page("byitem")
check(#bi.model.items == 5 and bi.group.value == "ah", "By item adds up the same selection: " .. tostring(bi.model.items and #bi.model.items))
do
  local first = bi.list.rows[1]
  local it = first.entry
  local name = it.item and ns.Ledger.ItemName(it.item) or it.name
  mock.click(first)
  check(ns.UI.tabs:Current() == "ledger" and lp.search:GetText() == name and #lp.model.rows > 0 and #lp.model.rows < 8, "a click shows that item's entries: " .. tostring(name))
  db.ledgerUI.search = nil
  lp.Refresh(); run(1)
  check(lp.search:GetText() == "" and db.ledgerUI.search == nil, "the search box follows the saved search")
end
db.ledgerUI.group = "all"
mock.typeText(lp.search, "trader"); run(1)
check(#lp.model.rows == 1 and db.ledgerUI.search == "trader", "search box")
mock.typeText(lp.search, ""); run(1)
db.ledgerUI.account = "gone"
lp.Refresh()
check(db.ledgerUI.account == "all" and #lp.model.rows == #rows, "an unknown account falls back to all")

do   -- minsta belopp: små poster göms, åt båda håll
  local big = 0
  for _, r in ipairs(rows) do if math.abs(r.e.copper or 0) >= 10000 then big = big + 1 end end
  db.ledgerUI.min = 10000
  lp.Refresh()
  check(big > 0 and big < #rows and #lp.model.rows == big, "smallest amount hides the small entries: " .. #lp.model.rows .. " of " .. #rows)
  local onlyBig = true
  for _, r in ipairs(lp.model.rows) do if math.abs(r.e.copper) < 10000 then onlyBig = false end end
  check(onlyBig and lp.min.options[2].label == "1g or more", "both income and spending are measured by size")
  db.ledgerUI.min = 0
  lp.Refresh()
  check(#lp.model.rows == #rows, "any amount shows everything again")
end

section("Overview cards")
ns.UI:ShowTab("overview")
local ov = ns.UI.tabs:Page("overview")
check(ov.model.ledger.income == income and ov.cards.income.value:GetText():find(W.FormatMoney(income, true), 1, true)
  and ov.cards.spending.value:GetText():find(W.FormatMoney(spending, true), 1, true), "income and spending cards")
check(ov.cards.income.sub:GetText():find("Mostly", 1, true) and ov.cards.spending.sub:GetText():find("Auction house", 1, true),
  "where it came from and went: " .. tostring(ov.cards.income.sub:GetText()) .. " / " .. tostring(ov.cards.spending.sub:GetText()))
mock.enter(ov.cards.income.hit)
check(table.concat(GameTooltip._lines, "\n"):find("Mail", 1, true), "every source is in the tooltip")
check(ns.UI_Overview.Mostly({ byGroup = {}, income = 0 }, "income") == "", "nothing recorded: no text")
db.ledgerUI.group, db.ledgerUI.min = "ah", 10000
mock.click(ov.cards.spending.hit)
check(ns.UI.tabs:Current() == "ledger" and db.ledgerUI.group == "all" and db.ledgerUI.min == 0 and db.ledgerUI.period == db.overview.period, "a click on the card opens Every change for the same period")
ns.UI:ShowTab("overview")

section("Vendor: fast clicks and emptied slots")
mock.fire("MERCHANT_SHOW")
GAME.bags[201] = { itemID = 110, stackCount = 1 }   -- värde 11
GAME.bags[202] = { itemID = 111, stackCount = 2 }   -- 24
GAME.bags[203] = { itemID = 112, stackCount = 1 }   -- 13
C_Container.UseContainerItem(2, 1); C_Container.UseContainerItem(2, 2); C_Container.UseContainerItem(2, 3)
n = #entries()
pay(35)
check(#entries() == n + 2 and is(last(1), { type = "VS", copper = 11, item = 110 }) and is(last(), { type = "VS", copper = 24, item = 111, qty = 2 }),
  "the first two of three are paid together: " .. show(last(1)) .. " / " .. show(last()))
pay(13)
check(is(last(), { type = "VS", copper = 13, item = 112 }), "and the third on its own: " .. show(last()))
mock.fire("MERCHANT_CLOSED"); run(6)
C_Container.GetContainerNumSlots = function(bag) return bag == 1 and 9 or 0 end
GAME.bags[109] = { itemID = 120, stackCount = 3 }
mock.fire("MERCHANT_SHOW")
GAME.bags[109] = nil                                 -- platsen hinner tömmas innan hooken läser den
C_Container.UseContainerItem(1, 9)
pay(63)
check(is(last(), { type = "VS", copper = 63, item = 120, qty = 3 }), "a slot that is already empty is read from what was there: " .. show(last()))
C_Container.UseContainerItem(1, 9)
pay(5); run(1)
check(is(last(), { type = "VS", copper = 5 }) and last().item == nil, "but only once")
mock.fire("MERCHANT_CLOSED"); run(6)

section("Vendor: sold some other way")
for k in pairs(GAME.bags) do GAME.bags[k] = nil end
GAME.bags[101] = { itemID = 130, stackCount = 2 }   -- 31 styck
GAME.bags[102] = { itemID = 131, stackCount = 1 }   -- 32
GAME.bags[103] = { itemID = 132, stackCount = 4 }   -- 33 styck
GAME.bags[104] = { itemID = 133, stackCount = 1 }
mock.fire("MERCHANT_SHOW")
GAME.bags[101], GAME.bags[102] = nil, nil            -- en sälj-skräp-knapp: inga klick som addonen ser
n = #entries()
pay(62); mock.fire("BAG_UPDATE_DELAYED"); pay(32)
check(#entries() == n, "the entry waits a moment for the bags")
run(1)
check(#entries() == n + 2 and is(last(1), { type = "VS", copper = 62, item = 130, qty = 2 }) and is(last(), { type = "VS", copper = 32, item = 131, qty = 1 }),
  "what left the bags explains the money: " .. show(last(1)) .. " / " .. show(last()))
GAME.bags[103] = { itemID = 132, stackCount = 1 }    -- tre av fyra sålda, till ett annat pris än väntat
pay(90); run(1)
check(is(last(), { type = "VS", copper = 90, item = 132, qty = 3 }), "one item gone gets the whole amount: " .. show(last()))
pay(7); run(1)
check(is(last(), { type = "VS", copper = 7 }) and last().item == nil, "nothing gone: no item")
GAME.bags[104] = nil
pay(34)
mock.fire("MERCHANT_CLOSED")
check(is(last(), { type = "VS", copper = 34, item = 133 }), "closing the vendor settles what is waiting: " .. show(last()))
run(6)

section("The mailbox is really closed")
mock.fire("MAIL_SHOW")
mock.fire("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", 5)
check(Ledger.ctx.open.mail, "another window closing is not the mailbox")
mock.fire("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", 17)
check(not Ledger.ctx.open.mail and not ns.Inventory.open.mail, "the game's general event closes it")
run(6)
n = #entries()
pay(33); mock.fire("CHAT_MSG_MONEY", "You loot 33 Copper"); run(2)
check(#entries() == n and db.lootBucket.copper == 33, "loot after a visit to the mailbox is loot, also when the chat line comes after the gold")
db.lootBucket = nil
run(6)
pay(700); mock.fire("QUEST_TURNED_IN", 5, 100, 700); run(2)
check(is(last(), { type = "QR", copper = 700 }), "and a quest that is reported after the gold: " .. show(last()))
pay(44); mock.fire("PLAYER_LOGOUT")
check(is(last(), { type = "OI", copper = 44 }), "nothing is lost when you log out at once")
run(6)

section("Mail emptied by another addon")
GAME.inbox = { { sender = "Auction House", subject = "x", money = 8800, invoice = "seller", itemName = "Linen Cloth", buyer = "Kim", count = 3 },
  { sender = "Pen Pal", subject = "hi", money = 77 }, { sender = "Nobody", money = 0 } }
_G.GetInboxNumItems = function() return #GAME.inbox end
mock.fire("MAIL_SHOW"); mock.fire("MAIL_INBOX_UPDATE")
table.remove(GAME.inbox, 1); mock.fire("MAIL_INBOX_UPDATE")
pay(8800)
check(is(last(), { type = "AS", copper = 8800, item = 2589, qty = 3, who = "Kim" }), "the letter that just left the inbox: " .. show(last()))
pay(77)
check(is(last(), { type = "MI", copper = 77, who = "Pen Pal" }), "and one that is still there: " .. show(last()))
pay(78); run(2)
check(is(last(), { type = "MI", copper = 78 }) and last().who == nil, "an amount no letter has")
GAME.ids["Mystery"] = 0
GAME.inbox = { { sender = "Auction House", money = 60, invoice = "seller", itemName = "Mystery", buyer = "Kim", count = 1 } }
TakeInboxMoney(1); pay(60)
check(is(last(), { type = "AS", name = "Mystery" }) and last().item == nil, "item 0 is no item: " .. show(last()))
GAME.inbox = {}
_G.GetInboxNumItems = nil
mock.fire("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", 17); run(6)

section("Tidying old entries")
do
  local t = ns.Now()
  local d = { snap = { char = { ["Bank Bylund"] = { name = "Bank Bylund" } } }, log = { ledger = { ["A B"] = { list = { { s = 1, t = t - 50, type = "MI", copper = 5 }, { s = 2, t = t - 40, type = "MI", copper = 6, who = "Kim" },
    { s = 3, t = t - 30, type = "AS", copper = 7, item = 0 }, { s = 4, t = t - 20, type = "MO", copper = -8 }, { s = 5, t = t + 5, type = "MI", copper = 9 },
    { s = 6, t = t + 6, type = "MO", copper = -150000, who = "Bank bylund" }, { s = 7, t = t + 6, type = "MO", copper = -30, who = "Bank bylund" },
    { s = 8, t = t + 6, type = "MO", copper = -150000, who = "Kim" } } } } } }
  local l = d.log.ledger["A B"].list
  check(Ledger.Tidy(d, t) == 3 and l[1].type == "OI" and l[1].was == "MI" and l[1].copper == 5 and l[1].t == t - 50, "mail without a sender becomes Other, the rest of the entry stays")
  check(l[2].type == "MI" and l[3].item == nil and l[4].type == "OO" and l[4].was == "MO" and l[8].type == "MO", "nor mail without a recipient; a real letter stays")
  check(l[6].type == "XO" and l[6].who == "Bank Bylund" and l[7].type == "MO" and l[7].who == "Bank Bylund", "gold to an own character is moved, however the name was typed; the postage is not")
  check(Ledger.OwnKey(d, "bank bylund") == "Bank Bylund" and Ledger.OwnKey(d, "Kim") == nil, "names in any case")
  check(Ledger.Tidy(d, t + 100) == 0 and l[5].type == "MI", "and not what is recorded after the fix")
end

io.write(("\nledger: %d passed, %d failed\n"):format(PASSED, FAILED))
return FAILED == 0
