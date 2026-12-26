-- Tester för M7: History (disenchanting, gathering, pickpocketing, tjänster) och History-fliken.
-- Körs efter boot.lua med inloggning och LEDGER_APIS (run.py); lootfönstret och spellnamnen läggs upp här.
local Store, Snap, Log, W, L, H = ns.Store, ns.Snap, ns.Log, ns.W, ns.L, ns.History
local db = ns.db
local me = ns.PlayerKey()
local LOOT, SPELLS, ZONE, FISHING = {}, { [13262] = "Disenchant", [921] = "Pick Pocket", [50000] = "Mining", [2366] = "Herb Gathering",
  [8613] = "Skinning", [11417] = "Portal: Orgrimmar", [133] = "Fireball" }, "The Barrens", false
_G.GetNumLootItems = function() return #LOOT end
_G.GetLootSlotInfo = function(i) local l = LOOT[i]; return 1, l.name or ("Item " .. tostring(l.item)), l.qty or 0 end
_G.GetLootSlotLink = function(i) local l = LOOT[i]; return l.item and ("|Hitem:" .. l.item .. ":0|h[x]|h") or nil end
_G.IsFishingLoot = function() return FISHING end
_G.GetRealZoneText = function() return ZONE end
_G.C_Spell = _G.C_Spell or {}
_G.C_Spell.GetSpellName = function(id) return SPELLS[id] end
local function entries() return Log.List(db, "hist", me) end
local function last() return entries()[#entries()] or {} end
local function castSpell(id, target, startFirst)
  mock.fire("UNIT_SPELLCAST_SENT", "player", target, "guid", id)
  if startFirst then mock.fire("UNIT_SPELLCAST_START", "player", "guid", id) end
end
local function done(id) mock.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", id) end
local function loot(list) LOOT = list; mock.fire("LOOT_READY"); mock.fire("LOOT_OPENED"); mock.fire("LOOT_CLOSED") end
run(5)

section("Helpers")
check(H.LootText({ { item = 5, qty = 2 }, { item = 3, qty = 1 }, { item = 5, qty = 1 } }) == "3:1,5:3", "loot as text, same item added up")
local back = H.ParseLoot("3:1,5:3")
check(#back == 2 and back[2].item == 5 and back[2].qty == 3 and #H.ParseLoot(nil) == 0, "and back")
check(H.ParseMoney("1 Gold\n3 Silver\n20 Copper") == 10320 and H.ParseMoney("45 Copper") == 45 and H.ParseMoney(nil) == 0, "coins from the loot window")
check(H.KindOf(13262) == "de" and H.KindOf(50000, "Mining") == "ga" and H.KindOf(133, "Fireball") == nil, "spells by id or name")

_G.GOLD_AMOUNT, _G.SILVER_AMOUNT, _G.COPPER_AMOUNT = "%d Gold", "%d Silber", "%d Kupfer"
check(H.ParseMoney("3 Silber\n20 Kupfer") == 320 and H.ParseMoney("3 Silver\n20 Copper") == 320, "coins in the game's own language")
_G.GOLD_AMOUNT, _G.SILVER_AMOUNT, _G.COPPER_AMOUNT = nil, nil, nil
check(H.KindOf(10248, "Herb Gathering") == "ga" and H.SPELLS["Pick Pocket"] == "pp", "names from the game")

section("Disenchanting")
castSpell(13262, nil, true)
GAME.bags[3] = { itemID = 2000, stackCount = 1 }
GAME.bags[4] = { itemID = 16204, stackCount = 5 }
C_Item.GetItemInfoInstant = function(id) return id, "", "", "", 1, (id == 2000 or id == 2001) and 4 or 7, 0 end   -- 2000 och 2001 är utrustning
mock.fire("ITEM_LOCK_CHANGED", 0, 4)
mock.fire("ITEM_LOCK_CHANGED", 0, 3)
done(13262)
loot({ { item = 10940, qty = 2 }, { item = 10938, qty = 1 } })
local e = last()
check(#entries() == 1 and e.kind == "de" and e.srcItem == 2000 and e.src == "Item 2000" and e.loot == "10938:1,10940:2" and e.zone == nil,
  "what was disenchanted and what came out: " .. tostring(e.src) .. " " .. tostring(e.loot))
loot({ { item = 1, qty = 1 } })
check(#entries() == 1, "the next loot window is not a disenchant")

GAME.bags[5] = { itemID = 2001, stackCount = 1 }
castSpell(13262)
C_Container.UseContainerItem(0, 5)          -- klick i väskan: kasten börjar strax efter
mock.fire("UNIT_SPELLCAST_START", "player", "guid", 13262)
mock.fire("ITEM_LOCK_CHANGED", 0, 4)        -- dammet från förra gången låses under tiden
done(13262)
loot({ { item = 10940, qty = 1 } })
check(last().srcItem == 2001 and last().src == "Item 2001", "the item clicked in the bag, not what happened to be locked: " .. tostring(last().src))
castSpell(13262, nil, true); mock.fire("ITEM_LOCK_CHANGED", 0, 4); done(13262)
loot({ { item = 10940, qty = 1 } })
check(last().srcItem == nil and last().src == nil and #entries() == 3, "a dust is never the source")
check(H.Source({ kind = "de", src = "Illusion Dust", srcItem = 16204 }) == nil and H.Source({ kind = "de", src = "Item 2000", srcItem = 2000 }) == "Item 2000"
  and H.Source({ kind = "ga", src = "Copper Vein" }) == "Copper Vein", "nor in entries saved before")
db.log.hist[me].list[3], db.log.hist[me].list[2] = nil, nil

section("Gathering")
castSpell(50000, "Copper Vein", true); done(50000)
LOOT = {}
mock.fire("LOOT_READY")
check(#entries() == 1, "an empty window is not recorded")
LOOT = { { item = 2770, qty = 3 }, { item = 774, qty = 1 } }
mock.fire("LOOT_READY"); mock.fire("LOOT_OPENED"); mock.fire("LOOT_CLOSED")
check(#entries() == 2, "but read once it has filled, and only once")
e = last()
check(e.kind == "ga" and e.src == "Copper Vein" and e.zone == "The Barrens" and e.loot == "774:1,2770:3", "mining: node, zone, loot")
castSpell(8613, "Plainstrider", true); done(8613)
run(10)
loot({ { item = 2318, qty = 1 } })
check(#entries() == 2, "a spell long before the loot does not count")
FISHING = true
loot({ { item = 6291, qty = 1 } })
FISHING = false
e = last()
check(e.kind == "ga" and e.src == "Fishing" and e.loot == "6291:1", "fishing")
castSpell(133, "Boar", true); done(133)
loot({ { item = 769, qty = 1 } })
check(#entries() == 3, "killing something and looting it is not recorded")

section("Pickpocketing")
castSpell(921, "Defias Thug"); done(921)
loot({ { name = "3 Silver\n20 Copper", qty = 0 }, { item = 4537, qty = 1 } })
e = last()
check(e.kind == "pp" and e.src == "Defias Thug" and e.copper == 320 and e.loot == "4537:1" and e.zone == "The Barrens", "mob, coins and items")

section("Services")
bf.money = 100000; mock.fire("PLAYER_MONEY")
castSpell(11417, nil, true); done(11417)
GAME.npc = { "Some", "Customer" }
mock.fire("TRADE_SHOW")
GAME.tradeGet = 5000
mock.fire("TRADE_MONEY_CHANGED"); mock.fire("TRADE_CLOSED")
bf.money = bf.money + 5000; mock.fire("PLAYER_MONEY")
e = last()
check(e.kind == "sv" and e.src == "Some Customer" and e.copper == 5000 and e.zone == "Portal: Orgrimmar", "gold in a trade, with the spell cast before: " .. tostring(e.src) .. " " .. tostring(e.zone))
check(Log.List(db, "ledger", me)[1].type == "TI", "and it is still in the ledger")
local n = #entries()
run(200)
mock.fire("TRADE_SHOW"); mock.fire("TRADE_MONEY_CHANGED"); mock.fire("TRADE_CLOSED")
bf.money = bf.money + 100; mock.fire("PLAYER_MONEY")
check(#entries() == n + 1 and last().zone == nil, "a later payment has no spell")
GAME.tradeGet, GAME.tradeGive = 0, 300
mock.fire("TRADE_SHOW"); mock.fire("TRADE_MONEY_CHANGED"); mock.fire("TRADE_CLOSED")
bf.money = bf.money - 300; mock.fire("PLAYER_MONEY")
check(#entries() == n + 1, "gold given away is not a service")

section("Rows and groups")
GAME = GAME or {}
_G.Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function(_, id) return ({ [10940] = 100, [10938] = 500, [2770] = 40 })[id] end } } }
ns.Prices.Clear()
local rows = H.Rows(db, { kind = "de" })
check(#rows == 1 and rows[1].value == 700 and #rows[1].loot == 2, "value at today's prices: " .. tostring(rows[1].value))
check(#H.Rows(db) == #entries() and #H.Rows(db, { kind = "ga" }) == 2 and #H.Rows(db, { kind = "sv", scope = { key = me } }) == 2
  and #H.Rows(db, { scope = { account = "nope" } }) == 0 and #H.Rows(db, { from = mock.now() + 5 }) == 0, "filters")
check(#H.Rows(db, { search = "copper vein" }) == 1 and #H.Rows(db, { search = "item 4537", nameOf = function(id) return "Item " .. id end }) == 1, "search in source and loot")
H.Add(db, me, { kind = "ga", src = "Copper Vein", zone = "The Barrens", loot = "2770:2" }, mock.now())
H.Add(db, me, { kind = "ga", src = "Copper Vein", zone = "Durotar", loot = "2770:4" }, mock.now())
local groups = {}
for _, g in ipairs(H.Grouped(H.Rows(db, { kind = "ga" }))) do groups[g.id] = g end
local g = groups["Copper Vein|The Barrens"]
check(g and g.count == 2 and g.loot[2770] == 5 and g.value == 5 * 40 + (774 % 50 + 1) and g.avg == math.floor(g.value / 2 + 0.5)
  and groups["Copper Vein|Durotar"].count == 1 and groups["Fishing|The Barrens"].count == 1, "gathering grouped per node and zone")
local t = H.Totals(H.Rows(db, { kind = "sv" }))
check(t.count == 2 and t.value == 5100 and t.copper == 5100 and t.avg == 2550, "totals")
local ds, key, round = Log.Parse(Log.Line("hist", me, entries()[1]))
check(ds == "hist" and round.kind == "de" and round.loot == "10938:1,10940:2" and round.srcItem == 2000, "entry round trip")

local per = {}
for _, it in ipairs(H.PerItem(H.Rows(db))) do per[it.id] = it end
check(per[2770] and per[2770].qty == 9 and per[2770].times == 3 and per[2770].value == 360 and per[2770].from[1].qty == 5 and per[2770].from[1].zone == "The Barrens"
  and per[2770].chars[me] == 9, "per item: amount, times, value and where from")
check(per.coins and per.coins.qty == 320 + 5100 and per.coins.value == 5420 and per.coins.item == nil, "coins are a row of their own")

section("What you gathered")
ns.UI:ShowTab("history")
local hp = ns.UI.tabs:Page("history")
check(ns.UI.tabs:Current() == "history" and hp.items:IsShown() and not hp.list:IsShown() and not hp.groups:IsShown() and #hp.model.rows == #entries(), "opens on everything, by item")
check(hp.model.items[1].value >= hp.model.items[#hp.model.items].value, "the most valuable first")
check(hp.summary:GetText():find(#entries() .. " |4time:times;", 1, true), "summary: " .. tostring(hp.summary:GetText()))
db.historyUI.what = "ga"; hp.Refresh()
check(#hp.model.rows == 4, "switching to gathering")
mock.click(hp.views.sources)
check(db.historyUI.view == "sources" and hp.groups:IsShown() and not hp.items:IsShown() and #hp.model.groups == 3, "by source")
mock.click(hp.views.times)
check(hp.list:IsShown() and not hp.groups:IsShown() and hp.views.times.on and not hp.views.sources.on, "every time")
mock.click(hp.views.items)
local row
for _, r in ipairs(hp.items.rows) do if r.entry and r.entry.item == 2770 then row = r end end
mock.click(row)
check(db.historyUI.view == "times" and #hp.model.rows == 3 and hp.search:GetText() == "Item 2770", "a click shows each time: " .. #hp.model.rows)
mock.click(hp.views.items)
check(db.historyUI.search == nil and #hp.model.rows == 4 and hp.search:GetText() == "", "and going back shows everything again")
mock.typeText(hp.search, "durotar"); run(1)
check(#hp.model.rows == 1, "search box")
mock.click(hp.views.times)
check(db.historyUI.search == "durotar", "a search you typed yourself stays")
mock.typeText(hp.search, "nothing like this"); run(1)
check(#hp.model.rows == 0 and hp.list.empty:GetText() == L.HI_NO_MATCH, "no match")
mock.typeText(hp.search, ""); run(1)
for _, v in ipairs({ "items", "sources", "times" }) do
  mock.click(hp.views[v])
  local t = ({ items = hp.items, sources = hp.groups, times = hp.list })[v]
  for _, c in ipairs(t.columns) do t.sort.key = c.key; hp.Refresh() end
  mock.enter(t.rows[1])
end
db.historyUI.account = "gone"
hp.Refresh()
check(db.historyUI.account == "all", "an unknown account falls back to all")

io.write(("\nhistory: %d passed, %d failed\n"):format(PASSED, FAILED))
return FAILED == 0
