-- Recipes.lua, UI/Recipes.lua, yrkena på karaktärens sida och raderna i tooltips (körs av run.py)
section("Reading professions and recipes")
local slots = { 1, nil, 3 }
local info = { [1] = { "Alchemy", 0, 285, 300, 0, 0, 171 }, [2] = { "Herbalism", 0, 300, 300, 0, 0, 182 }, [3] = { "Cooking", 0, 20, 75, 0, 0, 185 } }
_G.GetProfessions = function() return slots[1], slots[2], nil, nil, slots[3] end
_G.GetProfessionInfo = function(i) return (table.unpack or unpack)(info[i], 1, 7) end
local NAMES = { [100] = "Elixir of Testing", [101] = "Transmute: Arcanite", [102] = "Big Potion", [300] = "Enchant Boots - Speed", [400] = "Soup" }
_G.C_Spell = _G.C_Spell or {}
C_Spell.GetSpellName = function(id) return NAMES[id] end
C_Item.GetItemInfoInstant = function(id)
  if id == 900 or id == 901 then return id, "Recipe", "Alchemy", "", 1, 9, 6 end
  return id, "Trade Goods", "x", "", 1, 7, 0
end
local realName = C_Item.GetItemNameByID
C_Item.GetItemNameByID = function(id) return id == 900 and "Recipe: Transmute Arcanite" or id == 901 and "Recipe: Big Potion" or realName(id) end
_G.Enum = _G.Enum or {}
Enum.CraftingReagentType = { Basic = 1, Optional = 2 }
local open, linked = 171, false
local learned = { [100] = true, [101] = true, [102] = false }
local function slot(item, n, kind) return { reagents = { { itemID = item } }, quantityRequired = n, reagentType = kind or 1 } end
_G.C_TradeSkillUI = {
  IsTradeSkillLinked = function() return linked end,
  GetBaseProfessionInfo = function() return { professionID = open, professionName = "Alchemy", skillLevel = 285, maxSkillLevel = 300 } end,
  GetAllRecipeIDs = function() return { 102, 101, 100 } end,
  GetRecipeInfo = function(id) return { recipeID = id, learned = learned[id], name = NAMES[id] } end,
  GetRecipeSchematic = function(id)
    return { outputItemID = id + 5000, quantityMin = id == 100 and 2 or 1, reagentSlotSchematics = { slot(50, 3), slot(51, 1), slot(60, 1, 2) } }
  end,
}
mock.fire("ADDON_LOADED", ADDON_NAME)
mock.fire("PLAYER_LOGIN")
local db, me, Snap, R, Store = ns.db, ns.PlayerKey(), ns.Snap, ns.Recipes, ns.Store
run(40)
local of = R.Of(db, me)
check(#of == 2 and of[1].name == "Alchemy" and of[1].rank == 285 and of[2].id == 185 and of[1].recipes == nil, "the professions are read after login: " .. #of)
linked = true
mock.fire("TRADE_SKILL_SHOW"); run(2)
check(Snap.Get(db, "rec_171", me) == nil, "somebody else's linked profession is not saved")
linked = false
mock.fire("TRADE_SKILL_LIST_UPDATE"); run(2)
local rec = Snap.Get(db, "rec_171", me)
check(rec and #rec.list == 2 and rec.list[1].id == 100 and rec.list[1].out == 5100 and rec.list[1].qty == 2
  and table.concat(rec.list[1].mats, ",") == "50,3,51,1", "learned recipes, with their basic materials")
local t0 = rec.t
run(60); mock.fire("TRADE_SKILL_LIST_UPDATE"); run(2)
check(Snap.Get(db, "rec_171", me).t == t0, "the same list is not saved again")
learned[101] = false
mock.fire("TRADE_SKILL_LIST_UPDATE"); run(2)
check(#Snap.Get(db, "rec_171", me).list == 2, "a shorter list may be half loaded: wait")
learned[101] = true
run(10)
check(#Snap.Get(db, "rec_171", me).list == 2, "and it was")
learned[101] = false
mock.fire("TRADE_SKILL_LIST_UPDATE"); run(12)
check(#Snap.Get(db, "rec_171", me).list == 1, "two readings that agree: gone")
learned[101] = true
mock.fire("NEW_RECIPE_LEARNED"); run(2)
check(#Snap.Get(db, "rec_171", me).list == 2, "a new recipe is added")
open = 999
check(R.Capture() == nil and db.snap.rec_999 == nil, "an unknown profession is left alone")

do
  local keep = db.snap.prof[me]
  db.snap.prof[me] = nil
  local s = slots; slots = {}
  R.ScanProfessions()
  check(Snap.Get(db, "prof", me) and #R.Of(db, me) == 0, "a character without professions is read too")
  slots = s; db.snap.prof[me] = keep; ns:Fire("DataChanged")
end

section("A profession that is dropped")
slots = { 2, nil, 3 }
mock.fire("SKILL_LINES_CHANGED"); run(21)
check(#Snap.Get(db, "prof", me).list == 2 and R.Of(db, me)[1].id == 171, "not on the first reading")
run(10)
of = R.Of(db, me)
check(of[1].id == 182 and of[1].rank == 300 and #R.Index(db).list == 0, "after the second it is gone, and its recipes with it")
slots = { nil, nil, nil }
mock.fire("SKILL_LINES_CHANGED"); run(40)
check(#R.Of(db, me) == 2, "an empty answer is not believed")
slots = { 1, 2, 3 }
mock.fire("SKILL_LINES_CHANGED"); run(40)
check(#R.Of(db, me) == 3 and R.Of(db, me)[1].recipes == 2, "learned again")

section("To the other accounts")
do
  local ds, key, back = Snap.Parse(Snap.Line("rec_171", me, Snap.Get(db, "rec_171", me)))
  check(ds == "rec_171" and key == me and back.list[1].out == 5100 and back.list[1].mats[4] == 1 and back.list[2].id == 101, "recipes travel")
  local def = Store.datasets.rec_333
  back = Store.Decode(def, Store.Encode(def, { list = { { id = 300, mats = { 50, 2 } }, { id = 301, mats = {} } } }))
  check(#back.list == 2 and back.list[1].out == nil and back.list[1].mats[2] == 2 and #back.list[2].mats == 0, "an enchant makes no item")
  def = Store.datasets.prof
  back = Store.Decode(def, Store.Encode(def, { list = { { id = 171, name = "A, b: c;d", rank = 5, max = 75 } } }))
  check(back.list[1].name == "A, b: c;d" and back.list[1].max == 75, "professions travel")
  local sum = ns.Sync.Summary(db, ns.Now())
  check(sum:find("rec_171=", 1, true) and not sum:find("rec_333", 1, true), "an empty profession is not mentioned")
  local d = ns.Sync.Differing(db, (sum:gsub("rec_171=%x+\n?", "")), ns.Now())
  check(#d == 1 and d[1] == "rec_171", "one the other account lacks differs: " .. table.concat(d, ","))
end

section("From Profession Export")
Snap.Put(db, "char", "Bylund Druid", { name = "Bylund Druid", class = "MAGE", account = db.account.id, level = 40 }, ns.Now())
Snap.Put(db, "char", "Far Away", { name = "Far Away", class = "MAGE", account = "bbbbbbbb", level = 60 }, ns.Now())
_G.ProfessionExportDB = { chars = {
  ["Bylund Druid"] = { profs = {
    [171] = { id = 171, name = "Alchemy", skill = 236, max = 300, at = ns.Now() - 500, recipes = { { id = 102, n = "Big Potion", o = 5102, q = 1, r = { 50, 1 } }, { id = 100, o = 5100, q = 2, r = { 50, 3, 51, 1 } } } },
    [333] = { id = 333, name = "Enchanting", skill = 10, max = 75, at = ns.Now() - 900, recipes = { { id = 300, r = { 51, 2 } } } } } },
  ["Far Away"] = { profs = { [171] = { id = 171, name = "Alchemy", at = 5, recipes = { { id = 100, r = {} } } } } },
  [me] = { profs = { [171] = { id = 171, name = "Alchemy", at = ns.Now(), recipes = { { id = 102, r = {} } } } } } } }
check(R.Import(db) == 2 and R.Import(db) == 0, "missing professions are taken once")
of = R.Of(db, "Bylund Druid")
check(#of == 2 and of[1].name == "Alchemy" and of[1].rank == 236 and of[1].recipes == 2 and of[2].recipes == 1, "with their skill")
check(#R.Of(db, "Far Away") == 0 and #Snap.Get(db, "rec_171", me).list == 2, "not for other accounts, and not over what was read here")
ns:Fire("DataChanged"); run(1)

section("The Recipes page")
_G.Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function(_, id) return ({ [50] = 100, [51] = 1000, [5100] = 5000 })[id] end,
  GetVendorPriceByItemID = function() end, GetAuctionAgeByItemID = function() return 0 end } } }
local UI = ns.UI
UI:ShowTab("recipes")
local p = UI.tabs:Page("recipes")
check(UI.tabs:Section() == "crafting" and UI.tabs.subs.recipes and UI.tabs.subs.cooldowns, "Crafting has two pages")
check(#p.rows == 4 and p.summary:GetText():find("4 recipes", 1, true) and p.summary:GetText():find("Not read yet: " .. me .. " (Cooking)", 1, true), "all recipes, and what is missing: " .. p.summary:GetText())
local by = {}
for _, r in ipairs(p.rows) do by[r.id] = r end
check(#by[100].who == 2 and by[100].who[1].key == me and by[100].cost == 1300 and by[100].sell == 9500 and by[100].profit == 8200, "who, highest skill first; cost, sale after the cut, profit: " .. tostring(by[100].profit))
check(by[300].cost == 2000 and by[300].sell == nil and by[300].profit == nil and by[101].sell == nil, "no price where nothing is sold")
db.recipesUI.search = "arcan"; p.Refresh()
check(#p.rows == 1 and p.rows[1].id == 101 and p.search:GetText() == "arcan", "search by name")
db.recipesUI.search = "item 5102"; p.Refresh()
check(#p.rows == 1 and p.rows[1].id == 102, "or by the item it makes")
db.recipesUI.search, db.recipesUI.prof = nil, 333; p.Refresh()
check(#p.rows == 1 and p.rows[1].id == 300, "one profession")
db.recipesUI.prof, db.recipesUI.char = "all", me; p.Refresh()
check(#p.rows == 2, "one character")
db.recipesUI.char, db.recipesUI.prof = "Gone Person", 164; p.Refresh()
check(db.recipesUI.char == "all" and db.recipesUI.prof == "all" and #p.rows == 4, "a choice that no longer exists falls back")
local bags, bank = db.snap.inv_bags, db.snap.inv_bank
db.snap.inv_bags = { [me] = { items = { [50] = { n = 5, b = 9 } }, t = 1 } }
db.snap.inv_bank = { ["Bylund Druid"] = { items = { [50] = { n = 2, b = 0 }, [51] = { n = 9, b = 0 } }, t = 1 } }
mock.click(p.have); run(1)
check(#p.rows == 4 and (function() for _, r in ipairs(p.rows) do if r.id == 100 then return r.can end end end)() == 2, "enough materials, counted on all characters")
db.snap.inv_bank = {}; p.Refresh()
check(#p.rows == 1 and p.rows[1].id == 102 and p.rows[1].can == 5, "without the bank only one is left")
db.recipesUI.have = false; p.Refresh()
db.snap.inv_bags, db.snap.inv_bank = bags, bank
local row
for _, r in ipairs(p.list.rows) do if r.entry and r.entry.id == 100 then row = r end end
mock.enter(row); mock.leave(row)
mock.click(row)
check(ns.W.IsPopupShown() and UI.tabs:Current() == "recipes", "several can make it: a menu")
ns.W.ClosePopup()
for _, r in ipairs(p.list.rows) do if r.entry and r.entry.id == 300 then row = r end end
mock.enter(row); mock.leave(row)
mock.click(row)
check(UI.tabs:Current() == "character" and db.characterUI.key == "Bylund Druid", "one can make it: its page")

section("Professions on the character's page")
local c = UI.tabs:Page("character")
check(c.chips[1]:IsShown() and c.chips[1].title:GetText() == "Alchemy" and c.chips[1].rank:GetText():find("236", 1, true)
  and c.chips[2].title:GetText() == "Enchanting" and not c.chips[3]:IsShown(), "each with its skill")
mock.enter(c.chips[1]); mock.leave(c.chips[1])
c.chips[1]:GetScript("OnMouseUp")(c.chips[1])
check(UI.tabs:Current() == "recipes" and db.recipesUI.char == "Bylund Druid" and db.recipesUI.prof == 171 and #p.rows == 2, "a click shows its recipes")
db.recipesUI.char, db.recipesUI.prof = "all", "all"

section("Who can craft it, in the game's tooltips")
do
  local T, lines = ns.ItemTip, {}
  local tt = { AddLine = function(_, s) lines[#lines + 1] = s end, AddDoubleLine = function() end }
  check(T.AddCraft(tt, 5100) == 1 and lines[2]:find("Can be crafted by", 1, true) and lines[2]:find(me, 1, true) and lines[2]:find("Bylund Druid", 1, true), "an item: " .. tostring(lines[2]))
  lines = {}
  check(T.AddCraft(tt, 50) == 0 and #lines == 0, "nothing for an item nobody makes")
  check(T.AddCraft(tt, 900) == 2 and lines[2]:find("Known by", 1, true) and lines[2]:find(me, 1, true) and lines[3]:find("Not learned by", 1, true)
    and lines[3]:find("Bylund Druid", 1, true), "a recipe: who knows it and who does not, whatever the punctuation: " .. tostring(lines[3]))
  UI:ShowTab("settings")
  mock.click(UI.tabs:Page("settings").checks.craftTip)
  lines = {}
  check(db.settings.craftTip == false and T.AddCraft(tt, 5100) == 0 and #lines == 0, "Settings turns it off")
  mock.click(UI.tabs:Page("settings").checks.craftTip)
  db.tabsOff.recipes = true
  check(T.AddCraft(tt, 5100) == 0, "and so does turning the page off")
  db.tabsOff.recipes = nil
end

section("What a character is wearing")
do
  local G = ns.Gear
  local worn, loading, sent = {}, nil, nil
  _G.GetInventoryItemLink = function(_, slot) return worn[slot] and slot ~= loading and ("|cnIQ4:|Hitem:" .. worn[slot] .. "|h[Hat, big]|h|r") or nil end
  _G.GetInventoryItemID = function(_, slot) return worn[slot] and 1 or nil end
  C_Item.GetDetailedItemLevelInfo = function(link) return link:find("item:70", 1, true) and 60 or 41, false, 40 end
  C_Item.GetItemInfoInstant = function(id) return id, "", "", id == 71 and "INVTYPE_2HWEAPON" or "INVTYPE_HEAD", 1, 4, 0 end
  local gear = db.snap.gear
  if gear then gear[me] = nil end
  worn = { [1] = "70:1900::::::60:257:::1:2:::", [16] = "71::::::::60:::::::", [4] = "72:::" }
  loading = 16
  mock.fire("PLAYER_EQUIPMENT_CHANGED", 1, false); run(3)
  check(Snap.Get(db, "gear", me) == nil, "nothing is saved while an item is loading")
  loading = nil
  run(4)
  local rec = Snap.Get(db, "gear", me)
  check(rec and #rec.list == 2 and rec.list[1].item == 70 and rec.list[1].link == "item:70:1900::::::60:257:::1:2" and rec.list[1].ilvl == 60 and rec.list[2].slot == 16, "read a moment later, without the shirt")
  local g = G.Of(db, me)
  check(g.n == 2 and g.level == 50.5 and g.twoHanded and g.empty == 13, "average, and empty slots without the off hand of a two-hander: " .. g.empty)
  local ds, key, back = Snap.Parse(Snap.Line("gear", me, rec))
  check(ds == "gear" and key == me and #back.list == 2 and back.list[1].link == rec.list[1].link and back.list[1].item == 70 and back.list[2].ilvl == 41, "it travels, enchant and all")
  local t0 = rec.t
  run(30); mock.fire("PLAYER_EQUIPMENT_CHANGED", 1, false); run(3)
  check(Snap.Get(db, "gear", me).t == t0, "the same gear is not saved again")
  local keep = worn; worn = {}
  G.Scan()
  check(#Snap.Get(db, "gear", me).list == 2, "an empty reading at login is not believed")
  G.Scan(true)
  check(#Snap.Get(db, "gear", me).list == 0 and G.Of(db, me).level == nil, "but taking everything off is")
  worn = keep; G.Scan(true)

  ns.UI_Character.Open(me)
  local p = UI.tabs:Page("character")
  check(p.gear:IsShown() and not p.items:IsShown() and p.viewNote:GetText():find("51", 1, true) and p.viewNote:GetText():find("13 empty slots", 1, true), "the page opens on it: " .. tostring(p.viewNote:GetText()))
  local head, neck
  for _, r in ipairs(p.gear.rows) do if r.slot == 1 then head = r elseif r.slot == 2 then neck = r end end
  check(head.title:GetText():find("Item 70", 1, true) and head.level:GetText() == "60" and neck.title:GetText():find("Neck: empty", 1, true), "item and level, or the empty slot")
  mock.enter(head)
  check(GameTooltip._link == rec.list[1].link, "the tooltip is the item with its enchant")
  mock.leave(head); mock.enter(neck); mock.leave(neck); mock.click(head)
  mock.click(p.views.items)
  check(p.items:IsShown() and not p.gear:IsShown() and db.characterUI.view == "items", "Items is a click away")
  mock.click(p.views.gear)
  ns.UI_Character.Open("Far Away")
  check(p.gear.empty:IsShown() and not head:IsShown(), "never read: says how")

  local T, right = ns.ItemTip, {}
  local tt = { AddLine = function() end, AddDoubleLine = function(_, _, b) right[#right + 1] = b end }
  check(T.Add(tt, 70) == 1 and right[1]:find("equipped", 1, true), "tooltips say it is equipped: " .. tostring(right[1]))
  local function row(filter) for _, r in ipairs(ns.Inventory.Rows(db, filter)) do if r.item == 70 then return r end end end
  local r = row({ worn = true })
  check(r and r.by.worn == 1 and r.total == 1 and r.value == 0 and r.holders[me] == 1 and row({ worn = true, loc = "worn" }) and not row({ worn = true, loc = "bags" }) and not row({}), "on What you own, worth nothing")
end

io.write(("\nrecipes: %d passed, %d failed\n"):format(PASSED, FAILED))
return FAILED == 0
