local ADDON, ns = ...
-- History: vad disenchanting, gathering, pickpocketing och tjänster har gett.
--   dataset "hist" (logg, 400 dagar): { kind, src, srcItem, zone, copper, loot }
--     kind     "de" disenchanting | "ga" gathering | "pp" pickpocketing | "sv" tjänst (guld i en byteshandel)
--     src      vad det kom ifrån: föremålet som disenchantades, noden/djuret, moben, kunden
--     srcItem  itemID för det disenchantade föremålet, när det är känt
--     zone     zonen (gathering, pickpocketing)
--     copper   guld som följde med (pickpocketing, tjänst)
--     loot     "itemID:antal,itemID:antal"
-- Hur det känns igen: den inloggades senaste lyckade spell (UNIT_SPELLCAST_SUCCEEDED) strax före att ett
-- lootfönster öppnas (LOOT_READY). Spellen känns igen på id eller engelskt namn (History.SPELLS); innehållet läses
-- ur lootfönstret och antas bli lootat. Fiske känns igen på IsFishingLoot. En tjänst är guld man fått i en
-- byteshandel (ledgerns "Trade received"); spellen man kastade minuten innan sparas som vad tjänsten var.
-- Vilket föremål som disenchantades: det man klickade på i väskan strax innan (UseContainerItem/PickupContainerItem),
-- annars det som låstes under kasten. Bara utrustning räknas (History.CanDisenchant), för även andra föremål låses då.
-- Med Settings > Debug messages skrivs varje spell-före-loot ut, så okända spell-id:n går att lägga till.
local Store, Log = ns.Store, ns.Log
local History = {}
ns.History = History
History.KINDS = { "de", "ga", "pp", "sv" }
History.WINDOW = 4          -- sekunder mellan spellen och lootfönstret
History.SERVICE_WINDOW = 90 -- sekunder mellan en spell och betalningen för den

-- spell-id eller namn -> kind. Namnen på spelets eget språk läggs till ur History.NAMED (första gången de behövs),
-- för mining, örter och skinning har ett id per skill-nivå.
History.SPELLS = {
  [13262] = "de", ["Disenchant"] = "de",
  [921] = "pp", ["Pick Pocket"] = "pp",
  [2575] = "ga", [2366] = "ga", [8613] = "ga",
  ["Mining"] = "ga", ["Herb Gathering"] = "ga", ["Herbalism"] = "ga", ["Skinning"] = "ga", ["Fishing"] = "ga",
}

History.NAMED = { 13262, 921, 2575, 2366, 8613 }

Store.Register({ name = "hist", kind = "log", keep = 400 * 86400,
  fields = { { "kind", "s" }, { "src", "s" }, { "srcItem", "n" }, { "zone", "s" }, { "copper", "n" }, { "loot", "s" } } })

-- ---------------------------------------------------------------- loot som text
-- { { item, qty }, ... } <-> "id:n,id:n"
function History.LootText(list)
  local sum, ids, parts = {}, {}, {}
  for _, l in ipairs(list or {}) do
    if l.item then
      if not sum[l.item] then sum[l.item] = 0; ids[#ids + 1] = l.item end
      sum[l.item] = sum[l.item] + (l.qty or 1)
    end
  end
  table.sort(ids)
  for i, id in ipairs(ids) do parts[i] = ("%d:%d"):format(id, sum[id]) end
  return table.concat(parts, ",")
end
function History.ParseLoot(text)
  local out = {}
  for id, n in tostring(text or ""):gmatch("(%d+):(%d+)") do out[#out + 1] = { item = tonumber(id), qty = tonumber(n) } end
  return out
end

-- "1 Gold\n3 Silver\n20 Copper" -> koppar
function History.ParseMoney(text)
  if type(text) ~= "string" then return 0 end
  local low = text:lower()
  -- spelets egen text ("%d Gold", på dess språk), annars engelska
  local function amount(global, word)
    local own = type(_G[global]) == "string" and _G[global]:lower():match("^%%d%s*(.+)$")
    local n = own and low:match("(%d+)%s*" .. own:gsub("%p", "%%%0"))
    return tonumber(n or low:match("(%d+)%s*" .. word)) or 0
  end
  local g, s, c = amount("GOLD_AMOUNT", "gold"), amount("SILVER_AMOUNT", "silver"), amount("COPPER_AMOUNT", "copper")
  return g * 10000 + s * 100 + c
end

local localized
function History.KindOf(spellID, name)
  if not localized and C_Spell and C_Spell.GetSpellName then
    localized = true
    for _, id in ipairs(History.NAMED) do
      local ok, own = pcall(C_Spell.GetSpellName, id)
      if ok and type(own) == "string" and own ~= "" then History.SPELLS[own] = History.SPELLS[own] or History.SPELLS[id] end
    end
  end
  return History.SPELLS[spellID or 0] or (name and History.SPELLS[name]) or nil
end

-- Går föremålet att disenchanta? Vapen, rustning och yrkesutrustning; true när spelet inte kan svara.
local EQUIPMENT = { [2] = true, [4] = true, [19] = true }
function History.CanDisenchant(item)
  if not (C_Item and C_Item.GetItemInfoInstant) then return true end
  local r = { pcall(C_Item.GetItemInfoInstant, item) }
  local class = r[1] and tonumber(r[7])
  return class == nil or EQUIPMENT[class] == true
end

-- Vad posten kom ifrån: namn, itemID. nil när det inte är känt. Före 0.22.0 kunde fel föremål sparas som källa.
function History.Source(e)
  if e.kind == "de" and e.srcItem and not History.CanDisenchant(e.srcItem) then return nil end
  return e.src, e.srcItem
end

-- ---------------------------------------------------------------- skriva och läsa
function History.Add(db, key, entry, now)
  if entry.loot == "" then entry.loot = nil end
  if (entry.copper or 0) == 0 then entry.copper = nil end
  local e = Log.Append(db, "hist", key, entry, now)
  if ns.Comm and db == ns.db and key == ns.PlayerKey() then ns.Comm.Push(Log.Line("hist", key, e)) end
  if db.settings.debug then ns.Print(("history %s %s %s"):format(e.kind, tostring(e.src or ""), tostring(e.loot or e.copper or ""))) end
  ns.Debounce("HistoryChanged", 0.5, function() ns:Fire("DataChanged") end)
  return e
end

-- Värdet av en post: guldet plus lootet till dagens priser (det här kontots).
function History.Value(e)
  local v = e.copper or 0
  for _, l in ipairs(History.ParseLoot(e.loot)) do v = v + (ns.Prices.Of(l.item) or 0) * l.qty end
  return v
end

-- filter = { kind, scope = nil | { account } | { key }, from, search, nameOf = fn(itemID) }.
-- Returnerar rader { id, key, e, loot = { { item, qty } }, value } nyast först.
function History.Rows(db, filter)
  filter = filter or {}
  local scope = filter.scope
  local search = filter.search and filter.search ~= "" and filter.search:lower() or nil
  local out = {}
  for _, key in ipairs(Log.Keys(db, "hist")) do
    local ch = scope and scope.account and ns.Snap.Get(db, "char", key)
    if not scope or (scope.key and scope.key == key) or (ch and ch.account == scope.account) then
      for _, e in ipairs(Log.List(db, "hist", key)) do
        if (not filter.kind or e.kind == filter.kind) and (not filter.from or e.t >= filter.from) then
          local loot = History.ParseLoot(e.loot)
          local keep = true
          if search then
            local hay = key .. " " .. (History.Source(e) or "") .. " " .. (e.zone or "")
            if filter.nameOf then for _, l in ipairs(loot) do hay = hay .. " " .. filter.nameOf(l.item) end end
            keep = hay:lower():find(search, 1, true) ~= nil
          end
          if keep then out[#out + 1] = { id = key .. "#" .. e.s, key = key, e = e, loot = loot, value = History.Value(e) } end
        end
      end
    end
  end
  table.sort(out, function(a, b) if a.e.t ~= b.e.t then return a.e.t > b.e.t end return a.id > b.id end)
  return out
end

-- Samma rader per källa: { { id, kind, src (nil = okänd), srcItem, zone, count, value, copper, loot = { [item] = antal }, avg }, ... }.
-- Gathering grupperas på källa + zon, övrigt på källa.
function History.Grouped(rows)
  local by, out = {}, {}
  for _, r in ipairs(rows) do
    local e = r.e
    local src, srcItem = History.Source(e)
    local id = (src or "?") .. "|" .. (e.kind == "ga" and (e.zone or "") or e.kind)
    local g = by[id]
    if not g then
      g = { id = id, kind = e.kind, src = src, srcItem = srcItem, zone = e.kind == "ga" and e.zone or nil, count = 0, value = 0, copper = 0, loot = {} }
      by[id] = g
      out[#out + 1] = g
    end
    g.count, g.value, g.copper = g.count + 1, g.value + r.value, g.copper + (e.copper or 0)
    for _, l in ipairs(r.loot) do g.loot[l.item] = (g.loot[l.item] or 0) + l.qty end
  end
  for _, g in ipairs(out) do g.avg = math.floor(g.value / g.count + 0.5) end
  return out
end

-- Samma rader per föremål: { { id, item (nil = mynt), qty, times, unit, value, chars = { [namn] = antal },
-- from = { { src, zone, kind, qty }, ... } störst först }, ... }. Mynt räknas i koppar.
function History.PerItem(rows)
  local by, out = {}, {}
  local function add(r, item, qty)
    local id = item or "coins"
    local it = by[id]
    if not it then
      it = { id = id, item = item, qty = 0, times = 0, chars = {}, from = {}, src = {} }
      by[id] = it
      out[#out + 1] = it
    end
    it.qty, it.times = it.qty + qty, it.times + 1
    it.chars[r.key] = (it.chars[r.key] or 0) + qty
    local src = History.Source(r.e)
    local zone = r.e.kind ~= "sv" and r.e.zone or nil
    local from = r.e.kind .. "|" .. (src or "?") .. "|" .. (zone or "")
    local f = it.src[from]
    if not f then
      f = { src = src, zone = zone, kind = r.e.kind, qty = 0 }
      it.src[from] = f
      it.from[#it.from + 1] = f
    end
    f.qty = f.qty + qty
  end
  for _, r in ipairs(rows) do
    for _, l in ipairs(r.loot) do add(r, l.item, l.qty) end
    if (r.e.copper or 0) > 0 then add(r, nil, r.e.copper) end
  end
  for _, it in ipairs(out) do
    it.unit = it.item and ns.Prices.Of(it.item) or nil
    it.value = it.item and (it.unit or 0) * it.qty or it.qty
    table.sort(it.from, function(a, b)
      if a.qty ~= b.qty then return a.qty > b.qty end
      return (a.src or "") .. (a.zone or "") < (b.src or "") .. (b.zone or "")
    end)
  end
  return out
end

function History.Totals(rows)
  local t = { count = #rows, value = 0, copper = 0 }
  for _, r in ipairs(rows) do t.value, t.copper = t.value + r.value, t.copper + (r.e.copper or 0) end
  t.avg = t.count > 0 and math.floor(t.value / t.count + 0.5) or 0
  return t
end

-- ---------------------------------------------------------------- spelet
local function pack(...) return select("#", ...), { ... } end
local function call(fn, ...)
  if type(fn) ~= "function" then return nil end
  local n, r = pack(pcall(fn, ...))
  if not r[1] then return nil end
  return unpack(r, 2, n)
end
local function plain(v)
  if issecretvalue and issecretvalue(v) then return nil end
  return v
end

local cast          -- senaste lyckade spell: { at, id, name, kind, target, item, itemName }
local sent = {}     -- UNIT_SPELLCAST_SENT: målet för spellen som kastas
local casting       -- disenchant pågår: föremålet som låses är det som förstörs
local used          -- senast klickade utrustning i väskan: { at, item, name }
local handled       -- lootfönstret som är öppet är redan läst
History.state = function() return cast end

local function spellName(id)
  local name = C_Spell and call(C_Spell.GetSpellName, id)
  return type(plain(name)) == "string" and name or nil
end
local function zone()
  local z = plain(call(GetRealZoneText))
  return type(z) == "string" and z ~= "" and z or nil
end

-- Läser lootfönstret: föremål och mynt.
function History.ReadLoot()
  local items, copper = {}, 0
  for slot = 1, tonumber((call(GetNumLootItems))) or 0 do
    local _, name, qty = call(GetLootSlotInfo, slot)
    local link = plain(call(GetLootSlotLink, slot))
    local id = type(link) == "string" and tonumber(link:match("item:(%d+)"))
    if id then
      items[#items + 1] = { item = id, qty = tonumber(plain(qty)) or 1 }
    elseif type(plain(name)) == "string" and (tonumber(plain(qty)) or 0) == 0 then
      copper = copper + History.ParseMoney(name)
    end
  end
  return items, copper
end

function History.OnLoot()
  local db = ns.db
  if not db or handled then return end
  local now = ns.Now()
  local kind, c = nil, cast
  if c and now - c.at <= History.WINDOW then kind = c.kind end
  if not kind and call(IsFishingLoot) == true then kind, c = "ga", { name = "Fishing", target = "Fishing" } end
  if db.settings.debug and c and now - c.at <= History.WINDOW then
    ns.Print(("history probe: spell %s %s -> %s"):format(tostring(c.id), tostring(c.name), tostring(kind or "not recorded")))
  end
  if not kind then
    if c and cast == c then cast = nil end   -- en okänd spell skrivs ut en gång, inte för varje lootfönster-händelse
    return
  end
  local items, copper = History.ReadLoot()
  if #items == 0 and copper == 0 then return end   -- fönstret är inte fyllt än: nästa LOOT_READY eller LOOT_OPENED
  handled = true
  cast = nil
  local entry = { kind = kind, loot = History.LootText(items), copper = copper }
  if kind == "de" then
    entry.srcItem = c.item
    entry.src = c.itemName or c.target
  else
    entry.src = c.target or c.name
    entry.zone = zone()
  end
  History.Add(db, ns.PlayerKey(), entry, now)
end

local function bagItem(bag, slot)
  local info = bag and slot and C_Container and call(C_Container.GetContainerItemInfo, bag, slot)
  local id = type(info) == "table" and plain(info.itemID)
  if not id or not History.CanDisenchant(id) then return nil end
  local name = C_Item and call(C_Item.GetItemNameByID, id)
  return id, type(name) == "string" and name or nil
end
local function onUse(bag, slot)
  local item, name = bagItem(bag, slot)
  if item then used = { at = ns.Now(), item = item, name = name } end
end
if type(hooksecurefunc) == "function" and C_Container then
  for _, fn in ipairs({ "UseContainerItem", "PickupContainerItem" }) do
    if type(C_Container[fn]) == "function" then pcall(hooksecurefunc, C_Container, fn, onUse) end
  end
end
-- Föremålet man klickade på alldeles nyss, en gång.
local function takeUsed()
  local u = used
  used = nil
  if u and ns.Now() - u.at <= 2 then return u.item, u.name end
end

local f = CreateFrame("Frame")
History.failedEvents = ns.W.RegisterEvents(f, { "UNIT_SPELLCAST_SENT", "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_SUCCEEDED",
  "UNIT_SPELLCAST_INTERRUPTED", "UNIT_SPELLCAST_FAILED", "ITEM_LOCK_CHANGED", "LOOT_READY", "LOOT_OPENED", "LOOT_CLOSED" })
f:SetScript("OnEvent", function(self, event, a, b, c, d)
  if not ns.db then return end
  if event == "UNIT_SPELLCAST_SENT" then
    if a == "player" then sent = { target = type(plain(b)) == "string" and b ~= "" and b or nil, id = plain(d) } end
  elseif event == "UNIT_SPELLCAST_START" then
    local id = plain(c)
    if a == "player" and History.KindOf(id, spellName(id)) == "de" then
      casting = { at = ns.Now() }
      casting.item, casting.itemName = takeUsed()
    end
  elseif event == "UNIT_SPELLCAST_INTERRUPTED" or event == "UNIT_SPELLCAST_FAILED" then
    if a == "player" then casting = nil end
  elseif event == "ITEM_LOCK_CHANGED" then
    if casting and b and not casting.item then
      casting.item, casting.itemName = bagItem(a, b)
    end
  elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
    if a ~= "player" then return end
    local id = plain(c)
    local name = spellName(id)
    cast = { at = ns.Now(), id = id, name = name, kind = History.KindOf(id, name), target = sent.target,
      item = casting and casting.item, itemName = casting and casting.itemName }
    if cast.kind == "de" and not cast.item then cast.item, cast.itemName = takeUsed() end
    if not cast.kind and name then History.lastService = { at = cast.at, name = name } end
    casting, sent = nil, {}
  elseif event == "LOOT_READY" or event == "LOOT_OPENED" then
    History.OnLoot()
  elseif event == "LOOT_CLOSED" then
    handled = nil
  end
end)

-- Tjänster: guld man fått i en byteshandel (Ledger.lua säger till).
ns:On("LedgerEntry", function(e, key)
  if not ns.db or e.type ~= "TI" or (e.copper or 0) <= 0 then return end
  local s = History.lastService
  local what = s and ns.Now() - s.at <= History.SERVICE_WINDOW and s.name or nil
  History.Add(ns.db, key, { kind = "sv", src = e.who, zone = what, copper = e.copper }, ns.Now())
end)
