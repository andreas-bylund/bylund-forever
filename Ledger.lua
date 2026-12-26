local ADDON, ns = ...
-- Ledger: varje gång den inloggade karaktärens guld ändras skrivs en post om vad det var.
--   dataset "ledger" (logg, 400 dagar): { type, copper, item, qty, who, name }
--     type    kod ur Ledger.TYPES (två bokstäver)
--     copper  + in, - ut
--     item    itemID när det är känt; name = föremålets namn när bara namnet är känt (AH-fakturan ger bara namn)
--     qty     antal
--     who     motparten: köpare, avsändare, mottagare, försäljare
-- Hur en ändring tolkas (Ledger.Classify, ren funktion): PLAYER_MONEY ger skillnaden; sammanhanget är vilket fönster
-- som är öppet (handlare, post, AH, tränare, flygkarta) och vad som just gjorts (hookar på köp, sälj, reparera,
-- ta pengar ur ett brev, skicka brev, bud/köp/lägg ut på AH, quest inlämnad, loot, byteshandel).
--   AH-försäljning = pengar ur ett brev med säljfaktura (GetInboxInvoiceInfo). Köp på AH = guld som lämnar medan AH
--   är öppet; fungerar oavsett AH-addon eftersom det hänger på C_AuctionHouse-anropen, inte på fönstret.
--   Guld till eller från en egen karaktär (alla konton) är en flytt (XI/XO) och räknas varken som inkomst eller utgift.
--   Lootat guld samlas till en post per 15 minuter (db.lootBucket), så en kväll i en dungeon inte blir 400 rader.
-- Allt mot spelets API går via pcall; det som inte går att tolka blir "Other".
local Store, Snap, Log = ns.Store, ns.Snap, ns.Log
local Ledger = {}
ns.Ledger = Ledger
Ledger.KEEP = 400 * 86400
Ledger.LOOT_BUCKET = 900

-- kod -> grupp. Grupperna är filtren i Ledger-fliken och raderna i Overviews fördelning.
Ledger.TYPES = {
  AS = "ah", AB = "ah", AD = "ah", AR = "ah",
  VS = "vendor", VB = "vendor", RP = "vendor",
  MI = "mail", MO = "mail",
  QR = "quest", LT = "loot",
  TI = "trade", TO = "trade",
  FL = "service", TR = "service",
  XI = "transfer", XO = "transfer",
  OI = "other", OO = "other",
}
Ledger.GROUPS = { "ah", "vendor", "mail", "quest", "loot", "trade", "service", "transfer", "other" }

Store.Register({ name = "ledger", kind = "log", keep = Ledger.KEEP,
  fields = { { "type", "s" }, { "copper", "n" }, { "item", "n" }, { "qty", "n" }, { "who", "s" }, { "name", "s" } } })

-- ---------------------------------------------------------------- tolka
local function recent(p, now, window) return p ~= nil and now - (p.at or 0) <= (window or 5) end

-- Första väntande i kön som är färsk; den med rätt belopp (money) går före. Tas ur kön.
-- exact = bara den med rätt belopp.
local function take(queue, now, amount, window, exact)
  if not queue then return nil end
  for i = #queue, 1, -1 do
    if not recent(queue[i], now, window or 30) then table.remove(queue, i) end
  end
  local pick
  for i, p in ipairs(queue) do
    if amount and p.money == amount then pick = i; break end
  end
  pick = pick or (not exact and queue[1] and 1) or nil
  if not pick then return nil end
  return table.remove(queue, pick)
end

local function isOpen(ctx, what, now, grace)
  if ctx.open[what] then return true end
  local closed = ctx.closedAt[what]
  return closed ~= nil and now - closed <= (grace or 2)
end

-- delta = ändringen i koppar. ctx = { open = {}, closedAt = {}, pending = {}, isOwn = fn(name), canRepair = bool,
-- sellPrice = fn(item) }. Returnerar en lista poster { type, copper, item, qty, who, name }.
function Ledger.Classify(delta, ctx, now)
  local p = ctx.pending
  local own = ctx.isOwn or function() return false end
  local income = delta > 0

  if income and recent(p.quest, now, 5) then
    p.quest = nil
    return { { type = "QR", copper = delta } }
  end
  if recent(p.trade, now, 6) then
    local t = p.trade
    p.trade = nil
    local mine = t.who and own(t.who)
    return { { type = income and (mine and "XI" or "TI") or (mine and "XO" or "TO"), copper = delta, who = t.who } }
  end

  if isOpen(ctx, "mail", now) then
    if income then
      -- brevet som togs enligt hooken, annars det i inkorgen med samma belopp (en postaddon kan gå förbi hooken)
      local m = take(p.mailTake, now, delta, nil, true) or (ctx.fromInbox and ctx.fromInbox(delta, now)) or take(p.mailTake, now, delta)
      if not m then return { { type = recent(p.loot, now, 3) and "LT" or "MI", copper = delta } } end
      if m.kind == "sale" then return { { type = "AS", copper = delta, item = m.item, name = (not m.item) and m.name or nil, qty = m.qty, who = m.who } } end
      if m.kind == "refund" then return { { type = "AR", copper = delta, name = m.name } } end
      return { { type = own(m.who or "") and "XI" or "MI", copper = delta, who = m.who } }
    end
    local s = p.mailSend
    if recent(s, now, 8) then
      p.mailSend = nil
      local out = {}
      local sent = math.min(s.money or 0, -delta)
      if sent > 0 then out[#out + 1] = { type = own(s.who or "") and "XO" or "MO", copper = -sent, who = s.who } end
      if -delta - sent > 0 then out[#out + 1] = { type = "MO", copper = delta + sent, who = s.who } end   -- porto
      return out
    end
    return { { type = "MO", copper = delta } }   -- t.ex. postförskott
  end

  if isOpen(ctx, "ah", now) then
    if income then return { { type = "AR", copper = delta } } end
    if recent(p.ahPost, now, 10) then
      local a = p.ahPost
      p.ahPost = nil
      return { { type = "AD", copper = delta, item = a.item, qty = a.qty } }
    end
    local b = take(p.ahBuy, now, -delta, 20)
    return { { type = "AB", copper = delta, item = b and b.item, qty = b and b.qty } }
  end

  if isOpen(ctx, "merchant", now) then
    if income then
      local sells = p.sell or {}
      for i = #sells, 1, -1 do
        if not recent(sells[i], now, 5) then table.remove(sells, i) end
      end
      local price = ctx.sellPrice or function() return nil end
      local sum, known = 0, true
      for i, s in ipairs(sells) do
        s.worth = (price(s.item) or 0) * (s.qty or 1)
        if s.worth <= 0 then known = false end
        if s.worth == delta then
          table.remove(sells, i)
          return { { type = "VS", copper = delta, item = s.item, qty = s.qty, who = s.who } }
        end
        sum = sum + s.worth
      end
      if #sells == 1 then
        local s = table.remove(sells, 1)
        return { { type = "VS", copper = delta, item = s.item, qty = s.qty, who = s.who } }
      end
      -- flera sålda i samma händelse (snabba klick): de äldsta väntande som tillsammans ger beloppet, en post var
      local run = 0
      for k, s in ipairs(sells) do
        if s.worth <= 0 then break end
        run = run + s.worth
        if run == delta then
          local out = {}
          for _ = 1, k do
            local x = table.remove(sells, 1)
            out[#out + 1] = { type = "VS", copper = x.worth, item = x.item, qty = x.qty, who = x.who }
          end
          return out
        end
        if run > delta then break end
      end
      p.sell = {}
      return { { type = "VS", copper = delta, who = ctx.vendor } }
    end
    if recent(p.repair, now, 5) then
      p.repair = nil
      return { { type = "RP", copper = delta, who = ctx.vendor } }
    end
    local b = take(p.buy, now, nil, 5)
    if b then return { { type = "VB", copper = delta, item = b.item, qty = b.qty, who = b.who } } end
    return { { type = ctx.canRepair and "RP" or "VB", copper = delta, who = ctx.vendor } }
  end

  if not income and isOpen(ctx, "trainer", now) then return { { type = "TR", copper = delta } } end
  if not income and isOpen(ctx, "taxi", now, 5) then return { { type = "FL", copper = delta } } end
  if income and recent(p.loot, now, 3) then return { { type = "LT", copper = delta } } end
  return { { type = income and "OI" or "OO", copper = delta } }
end

-- ---------------------------------------------------------------- skriva
-- En post för karaktären key. Returnerar posten. Skickas till de andra kontona (Comm.Push samlar i 3 s).
function Ledger.Add(db, key, entry, now)
  local e = Log.Append(db, "ledger", key, entry, now)
  if ns.Comm and key == ns.PlayerKey() then ns.Comm.Push(Log.Line("ledger", key, e)) end
  if db.settings.debug then
    ns.Print(("ledger %s %s %s"):format(e.type, ns.W.FormatMoney(e.copper), tostring(e.item or e.name or e.who or "")))
  end
  ns.Debounce("LedgerChanged", 0.5, function() ns:Fire("DataChanged") end)
  return e
end

-- Lootat guld: läggs i hinken; hinken skrivs som en post när den är 15 minuter gammal (eller force).
function Ledger.Loot(db, key, copper, now)
  local b = db.lootBucket
  if b and (b.key ~= key or now - b.t >= Ledger.LOOT_BUCKET) then Ledger.FlushLoot(db, now, true); b = nil end
  if not b then b = { key = key, t = math.floor(now), copper = 0 }; db.lootBucket = b end
  b.copper = b.copper + copper
end

function Ledger.FlushLoot(db, now, force)
  local b = db.lootBucket
  if not b or not (force or now - b.t >= Ledger.LOOT_BUCKET) then return nil end
  db.lootBucket = nil
  if (b.copper or 0) == 0 then return nil end
  local e = Log.Append(db, "ledger", b.key, { type = "LT", copper = b.copper, t = b.t }, now)
  if ns.Comm and db == ns.db then ns.Comm.Push(Log.Line("ledger", b.key, e)) end
  return e
end

-- ---------------------------------------------------------------- läsa
-- filter = { scope = nil | { account } | { key }, from, to, group, search }. Returnerar rader
-- { id, key, e = posten, group } nyast först. Hinken med loot (inte skriven än) kommer med som en rad med pending = true.
function Ledger.Rows(db, filter)
  filter = filter or {}
  local scope = filter.scope
  local search = filter.search and filter.search ~= "" and filter.search:lower() or nil
  local out = {}
  local function consider(key, e, pending)
    if filter.from and e.t < filter.from then return end
    if filter.to and e.t > filter.to then return end
    local group = Ledger.TYPES[e.type] or "other"
    if filter.group and filter.group ~= "all" and group ~= filter.group then return end
    if filter.min and filter.min > 0 and math.abs(e.copper or 0) < filter.min then return end
    if search then
      local hay = (key .. " " .. (e.who or "") .. " " .. (e.name or "") .. " " .. (e.item and Ledger.ItemName(e.item) or "")):lower()
      if not hay:find(search, 1, true) then return end
    end
    out[#out + 1] = { id = key .. "#" .. (e.s or 0), key = key, e = e, group = group, pending = pending }
  end
  local function wanted(key)
    if not scope then return true end
    if scope.key then return key == scope.key end
    local ch = Snap.Get(db, "char", key)
    return ch ~= nil and ch.account == scope.account
  end
  for _, key in ipairs(Log.Keys(db, "ledger")) do
    if wanted(key) then
      for _, e in ipairs(Log.List(db, "ledger", key)) do consider(key, e) end
    end
  end
  local b = db.lootBucket
  if b and (b.copper or 0) ~= 0 and wanted(b.key) then consider(b.key, { type = "LT", copper = b.copper, t = b.t, s = 0 }, true) end
  table.sort(out, function(a, b2)
    if a.e.t ~= b2.e.t then return a.e.t > b2.e.t end
    return a.id > b2.id
  end)
  return out
end

-- Summor för rader: { income, spending, net, moved, byGroup = { [grupp] = { income, spending } } }.
-- Flyttar mellan egna karaktärer räknas bara i moved.
function Ledger.Totals(rows)
  local t = { income = 0, spending = 0, moved = 0, byGroup = {} }
  for _, r in ipairs(rows) do
    local c = r.e.copper or 0
    if r.group == "transfer" then
      if c > 0 then t.moved = t.moved + c end
    else
      local g = t.byGroup[r.group]
      if not g then g = { income = 0, spending = 0 }; t.byGroup[r.group] = g end
      if c > 0 then t.income = t.income + c; g.income = g.income + c
      else t.spending = t.spending - c; g.spending = g.spending - c end
    end
  end
  t.net = t.income - t.spending
  return t
end

-- Per föremål: { { id, item, name, sold, earned, bought, spent, net }, ... }. Bara poster med ett föremål.
function Ledger.PerItem(rows)
  local by, out = {}, {}
  for _, r in ipairs(rows) do
    local e = r.e
    local id = e.item and ("i" .. e.item) or (e.name and e.name ~= "" and ("n" .. e.name)) or nil
    if id and r.group ~= "transfer" and e.type ~= "AR" then   -- ett återbetalt bud är varken köp eller försäljning
      local it = by[id]
      if not it then
        it = { id = id, item = e.item, name = e.name, sold = 0, earned = 0, bought = 0, spent = 0 }
        by[id] = it
        out[#out + 1] = it
      end
      local c = e.copper or 0
      if e.type == "AD" then it.spent = it.spent - c                 -- insättningen är en kostnad, inget köp
      elseif c > 0 then it.sold = it.sold + (e.qty or 1); it.earned = it.earned + c
      else it.bought = it.bought + (e.qty or 1); it.spent = it.spent - c end
    end
  end
  for _, it in ipairs(out) do it.net = it.earned - it.spent end
  return out
end

function Ledger.ItemName(item, onLoad)
  if ns.W.ItemName then
    local ok, name = pcall(ns.W.ItemName, item, onLoad)
    if ok and name then return name end
  end
  return "item:" .. tostring(item)
end

-- ---------------------------------------------------------------- spelet
local ctx = { open = {}, closedAt = {}, pending = { mailTake = {}, ahBuy = {}, buy = {}, sell = {} } }
Ledger.ctx = ctx
local last, loginAt

-- pcall som klarar nil mitt i svaret (GetInboxHeaderInfo börjar med två nil): antalet värden räknas med select("#").
local function pack(...) return select("#", ...), { ... } end
local function call(fn, ...)
  if type(fn) ~= "function" then return nil end
  local n, r = pack(pcall(fn, ...))
  if not r[1] then return nil end
  return unpack(r, 2, n)
end
local function plain(v)   -- "secret values" i 12.x går inte att använda
  if issecretvalue and issecretvalue(v) then return nil end
  return v
end

-- Den egna karaktären som heter så, eller nil. Mottagaren av ett brev är det spelaren skrev, så "Bank bylund" är "Bank Bylund".
function Ledger.OwnKey(db, name)
  local key = Store.NormalizeName(name)
  if not key or not db then return nil end
  if Snap.Get(db, "char", key) then return key end
  local low = key:lower()
  for own in pairs(Snap.All(db, "char")) do if own:lower() == low then return own end end
end
function Ledger.IsOwn(name) return Ledger.OwnKey(ns.db, name) ~= nil end
ctx.isOwn = Ledger.IsOwn
ctx.sellPrice = function(item)
  if not (item and C_Item and C_Item.GetItemInfo) then return nil end
  return (select(11, call(C_Item.GetItemInfo, item)))
end

local function unitName(unit)
  local first, surname = call(UnitNameUnmodified or UnitName, unit)
  first, surname = plain(first), plain(surname)
  if type(first) ~= "string" then return nil end
  return Store.FullName(first, surname) or first
end
local function itemFromLink(link)
  return type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
end

-- Vad som ligger på varje väskplats medan en handlare är öppen: [väska * 1000 + plats] = { itemID, stackCount, hasNoValue }.
Ledger.slots = {}
function Ledger.CacheBags()
  local slots = {}
  if C_Container and C_Container.GetContainerNumSlots then
    for bag = 0, tonumber(NUM_TOTAL_EQUIPPED_BAG_SLOTS) or tonumber(NUM_BAG_SLOTS) or 4 do
      for slot = 1, tonumber((call(C_Container.GetContainerNumSlots, bag))) or 0 do
        local info = call(C_Container.GetContainerItemInfo, bag, slot)
        if type(info) == "table" and info.itemID then
          slots[bag * 1000 + slot] = { itemID = info.itemID, stackCount = info.stackCount, hasNoValue = info.hasNoValue }
        end
      end
    end
  end
  Ledger.slots = slots
end

local function open(what) ctx.open[what] = true end
local function close(what) ctx.open[what] = nil; ctx.closedAt[what] = ns.Now() end

-- Inkorgens brev med pengar, och de som nyss försvann ur den: pengarna kan komma efter att brevet är borta.
Ledger.inbox, Ledger.taken = {}, {}
function Ledger.FromInbox(amount, now)
  for i = #Ledger.taken, 1, -1 do if now - Ledger.taken[i].goneAt > 10 then table.remove(Ledger.taken, i) end end
  for _, list in ipairs({ Ledger.taken, Ledger.inbox }) do
    for i, m in ipairs(list) do if m.money == amount then return table.remove(list, i) end end
  end
end
ctx.fromInbox = Ledger.FromInbox

-- Inkomst som inget förklarar ännu ("Other", eller post utan känt brev): spelet säger ofta efter pengarna att de var loot
-- (CHAT_MSG_MONEY) eller en quest. Vänta ett ögonblick innan posten skrivs.
Ledger.WAIT = 1.5
local unsure = {}
function Ledger.ResolveUnsure()
  local list, db, p = unsure, ns.db, ctx.pending
  unsure = {}
  for _, u in ipairs(list) do
    local e = u.e
    if p.quest and p.quest.at >= u.at and p.quest.money == e.copper then
      p.quest = nil
      e.type = "QR"
    end
    if e.type ~= "QR" and p.loot and p.loot.at >= u.at then Ledger.Loot(db, u.key, e.copper, u.at)
    else
      e.t = math.floor(u.at)
      Ledger.Add(db, u.key, e, ns.Now())
      ns:Fire("LedgerEntry", e, u.key)
    end
  end
end

function Ledger.OnMoney()
  local db = ns.db
  local cur = plain(call(GetMoney))
  if not db or type(cur) ~= "number" then return end
  local now = ns.Now()
  if cur <= 0 and (not loginAt or now - loginAt < 10) then return end   -- nolla medan karaktären laddas
  if not last then last = cur return end
  local delta = cur - last
  last = cur
  if delta == 0 then return end
  ctx.vendor = ctx.open.merchant and unitName("npc") or nil
  ctx.canRepair = ctx.open.merchant and call(CanMerchantRepair) == true
  local key = ns.PlayerKey()
  for _, e in ipairs(Ledger.Classify(delta, ctx, now)) do
    if e.type == "LT" then
      Ledger.Loot(db, key, e.copper, now)
    elseif e.type == "OI" or (e.type == "MI" and not e.who) then
      unsure[#unsure + 1] = { e = e, key = key, at = now }
      ns.Debounce("LedgerUnsure", Ledger.WAIT, Ledger.ResolveUnsure)
    elseif e.type == "VS" and not e.item and ctx.open.merchant then
      -- sålt utan att addonen såg vad (drag till handlaren, sälj-skräp-knapp, en annan addon): vänta ett ögonblick
      -- och se vad som försvunnit ur väskorna
      local u = Ledger.unexplained
      if not u then u = { copper = 0, t = math.floor(now), who = e.who, key = key }; Ledger.unexplained = u end
      u.copper = u.copper + e.copper
      ns.Debounce("LedgerVendorDiff", 0.5, Ledger.ResolveVendor)
    else
      Ledger.Add(db, key, e, now)
      ns:Fire("LedgerEntry", e, key)   -- History.lua: guld i en byteshandel är en tjänst
    end
  end
end

-- Vendor-inkomst utan känt föremål: jämför väskorna med hur de såg ut (Ledger.slots). Stämmer värdet av det som
-- försvunnit med beloppet blir det en post per föremål; har exakt ett föremål försvunnit får det hela beloppet;
-- annars en post utan föremål.
function Ledger.ResolveVendor()
  local u, db = Ledger.unexplained, ns.db
  Ledger.unexplained = nil
  if not u or not db then return end
  local before, old = {}, Ledger.slots
  for _, it in pairs(old) do
    if not it.hasNoValue then before[it.itemID] = (before[it.itemID] or 0) + (tonumber(it.stackCount) or 1) end
  end
  Ledger.CacheBags()
  local after = {}
  for _, it in pairs(Ledger.slots) do after[it.itemID] = (after[it.itemID] or 0) + (tonumber(it.stackCount) or 1) end
  local gone, sum, known = {}, 0, true
  for item, n in pairs(before) do
    local d = n - (after[item] or 0)
    if d > 0 then
      local worth = (ctx.sellPrice(item) or 0) * d
      if worth <= 0 then known = false end
      sum = sum + worth
      gone[#gone + 1] = { item = item, qty = d, worth = worth }
    end
  end
  table.sort(gone, function(a, b) return a.item < b.item end)
  local now = ns.Now()
  if #gone > 0 and known and sum == u.copper then
    for _, g in ipairs(gone) do Ledger.Add(db, u.key, { type = "VS", copper = g.worth, item = g.item, qty = g.qty, who = u.who, t = u.t }, now) end
  elseif #gone == 1 then
    Ledger.Add(db, u.key, { type = "VS", copper = u.copper, item = gone[1].item, qty = gone[1].qty, who = u.who, t = u.t }, now)
  else
    Ledger.Add(db, u.key, { type = "VS", copper = u.copper, who = u.who, t = u.t }, now)
  end
end

-- Brevet på plats index i inkorgen, som väntande uttag (innan pengarna kommit).
local function mailInfo(index)
  local _, _, sender, subject, money = call(GetInboxHeaderInfo, index)
  money = plain(money)
  if type(money) ~= "number" or money <= 0 then return nil end
  local m = { at = ns.Now(), money = money, who = plain(sender), kind = "mail" }
  local invoice, itemName, player, _, _, _, _, _, _, _, count = call(GetInboxInvoiceInfo, index)
  if plain(invoice) == "seller" then
    m.kind, m.name, m.who, m.qty = "sale", plain(itemName), plain(player), tonumber(plain(count))
    if m.name and C_Item and C_Item.GetItemIDForItemInfo then m.item = tonumber((call(C_Item.GetItemIDForItemInfo, m.name))) end
    if m.item == 0 then m.item = nil end   -- spelet känner inte till föremålet än: namnet får räcka
  elseif type(subject) == "string" and plain(subject) and AUCTION_OUTBID_MAIL_SUBJECT then
    local pattern = "^" .. AUCTION_OUTBID_MAIL_SUBJECT:gsub("[%(%)%.%+%-%*%?%[%]%^%$]", "%%%0"):gsub("%%s", "(.+)") .. "$"
    local name = subject:match(pattern)
    if name then m.kind, m.name = "refund", name end
  end
  return m
end

function Ledger.ReadInbox()
  local count = tonumber((call(GetInboxNumItems)))
  if not count or not ctx.open.mail then return end
  local function id(m) return m.money .. "|" .. tostring(m.who) .. "|" .. tostring(m.name) end
  local list, left = {}, {}
  for i = 1, count do
    local m = mailInfo(i)
    if m then list[#list + 1] = m; left[id(m)] = (left[id(m)] or 0) + 1 end
  end
  for _, m in ipairs(Ledger.inbox) do
    local k = id(m)
    if (left[k] or 0) > 0 then left[k] = left[k] - 1 else m.goneAt = ns.Now(); Ledger.taken[#Ledger.taken + 1] = m end
  end
  Ledger.inbox = list
end

local function hook(tbl, name, fn)
  if type(hooksecurefunc) ~= "function" then return end
  if tbl then
    if type(tbl[name]) == "function" then pcall(hooksecurefunc, tbl, name, fn) end
  elseif type(_G[name]) == "function" then
    pcall(hooksecurefunc, name, fn)
  end
end

local hooked
local function installHooks()
  if hooked then return end
  hooked = true
  local p = ctx.pending
  local function takeMail(index)
    local m = mailInfo(index)
    if m then p.mailTake[#p.mailTake + 1] = m end
  end
  hook(nil, "TakeInboxMoney", takeMail)
  hook(nil, "AutoLootMailItem", takeMail)
  hook(nil, "SendMail", function(recipient)
    p.mailSend = { at = ns.Now(), who = Ledger.OwnKey(ns.db, plain(recipient)) or Store.NormalizeName(plain(recipient)) or plain(recipient), money = tonumber(plain(call(GetSendMailMoney))) or 0 }
  end)
  hook(nil, "BuyMerchantItem", function(index, qty)
    local info = C_MerchantFrame and call(C_MerchantFrame.GetItemInfo, index)
    p.buy[#p.buy + 1] = { at = ns.Now(), item = itemFromLink(call(GetMerchantItemLink, index)),
      qty = (tonumber(qty) or 1) * ((type(info) == "table" and tonumber(info.stackCount)) or 1), who = unitName("npc") }
  end)
  hook(nil, "BuybackItem", function(slot)
    p.buy[#p.buy + 1] = { at = ns.Now(), item = itemFromLink(call(GetBuybackItemLink, slot)), qty = 1, who = unitName("npc") }
  end)
  hook(nil, "RepairAllItems", function(guildBank)
    if not guildBank then p.repair = { at = ns.Now() } end
  end)
  hook(C_Container, "UseContainerItem", function(bag, slot)
    if not ctx.open.merchant then return end
    -- hooken körs efter anropet: platsen kan redan vara tom, och då gäller det som låg där nyss (Ledger.slots)
    local info = call(C_Container.GetContainerItemInfo, bag, slot)
    local id = (tonumber(bag) or 0) * 1000 + (tonumber(slot) or 0)
    if not (type(info) == "table" and info.itemID) then info = Ledger.slots[id] end
    Ledger.slots[id] = nil
    if type(info) == "table" and info.itemID and not info.hasNoValue then
      p.sell[#p.sell + 1] = { at = ns.Now(), item = info.itemID, qty = tonumber(info.stackCount) or 1, who = unitName("npc") }
    end
  end)
  if C_AuctionHouse then
    local function posted(loc, _, quantity)
      p.ahPost = { at = ns.Now(), item = C_Item and tonumber((call(C_Item.GetItemID, loc))) or nil, qty = tonumber(quantity) or 1 }
    end
    hook(C_AuctionHouse, "PostItem", posted)
    hook(C_AuctionHouse, "PostCommodity", posted)
    hook(C_AuctionHouse, "PlaceBid", function(auctionID, amount)
      local info = call(C_AuctionHouse.GetAuctionInfoByID, auctionID)
      p.ahBuy[#p.ahBuy + 1] = { at = ns.Now(), money = tonumber(amount), qty = 1,
        item = type(info) == "table" and (info.itemKey and info.itemKey.itemID or info.itemID) or nil }
    end)
    hook(C_AuctionHouse, "ConfirmCommoditiesPurchase", function(itemID, quantity)
      p.ahBuy[#p.ahBuy + 1] = { at = ns.Now(), item = tonumber(itemID), qty = tonumber(quantity) or 1 }
    end)
  end
end

local WINDOWS = {
  MERCHANT_SHOW = { "merchant", true }, MERCHANT_CLOSED = { "merchant" },
  MAIL_SHOW = { "mail", true }, MAIL_CLOSED = { "mail" },
  AUCTION_HOUSE_SHOW = { "ah", true }, AUCTION_HOUSE_CLOSED = { "ah" },
  TRAINER_SHOW = { "trainer", true }, TRAINER_CLOSED = { "trainer" },
  TAXIMAP_OPENED = { "taxi", true }, TAXIMAP_CLOSED = { "taxi" },
}
-- MAIL_CLOSED finns inte längre i spelet: postlådan stängs med den allmänna händelsen och sorten 17. Utan den räknades allt
-- guld efter ett besök vid postlådan som post tills man loggade ut.
Ledger.MAIL_INTERACTION = Enum and Enum.PlayerInteractionType and Enum.PlayerInteractionType.MailInfo or 17
local function mailClosed()
  close("mail")
  Ledger.inbox = {}
end
local events = { "PLAYER_MONEY", "QUEST_TURNED_IN", "CHAT_MSG_MONEY", "LOOT_OPENED", "TRADE_SHOW", "TRADE_MONEY_CHANGED",
  "PLAYER_TRADE_MONEY", "TRADE_ACCEPT_UPDATE", "TRADE_CLOSED", "PLAYER_LOGOUT", "BAG_UPDATE_DELAYED",
  "MAIL_INBOX_UPDATE", "LOOT_READY", "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" }
for name in pairs(WINDOWS) do events[#events + 1] = name end
local f = CreateFrame("Frame")
Ledger.failedEvents = ns.W.RegisterEvents(f, events)
local tradeSeen
f:SetScript("OnEvent", function(self, event, ...)
  if not ns.db then return end
  local p, now = ctx.pending, ns.Now()
  local w = WINDOWS[event]
  if w then
    if event == "MAIL_CLOSED" then mailClosed() elseif w[2] then open(w[1]) else close(w[1]) end
    if event == "MAIL_SHOW" then Ledger.ReadInbox() end
    if event == "MERCHANT_SHOW" then Ledger.CacheBags()
    elseif event == "MERCHANT_CLOSED" then Ledger.ResolveVendor(); Ledger.slots = {} end
  elseif event == "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" then
    if ... == Ledger.MAIL_INTERACTION then mailClosed() end
  elseif event == "MAIL_INBOX_UPDATE" then
    Ledger.ReadInbox()
  elseif event == "BAG_UPDATE_DELAYED" then
    -- medan en försäljning väntar på jämförelsen måste bilden av väskorna vara den från före
    if ctx.open.merchant and not Ledger.unexplained then Ledger.CacheBags() end
  elseif event == "PLAYER_MONEY" then
    Ledger.OnMoney()
  elseif event == "QUEST_TURNED_IN" then
    local _, _, money = ...
    money = plain(money)
    if type(money) == "number" and money > 0 then p.quest = { at = now, money = money } end
  elseif event == "CHAT_MSG_MONEY" or event == "LOOT_OPENED" or event == "LOOT_READY" then
    p.loot = { at = now }
  elseif event == "TRADE_SHOW" then
    tradeSeen = { who = unitName("NPC") }
  elseif event == "TRADE_MONEY_CHANGED" or event == "PLAYER_TRADE_MONEY" or event == "TRADE_ACCEPT_UPDATE" then
    tradeSeen = tradeSeen or { who = unitName("NPC") }
    tradeSeen.give = tonumber(plain(call(GetPlayerTradeMoney))) or 0
    tradeSeen.get = tonumber(plain(call(GetTargetTradeMoney))) or 0
  elseif event == "TRADE_CLOSED" then
    -- stängs även när bytet avbryts: då ändras inget guld och det väntande glöms efter några sekunder
    if tradeSeen and ((tradeSeen.give or 0) > 0 or (tradeSeen.get or 0) > 0) then
      p.trade = { at = now, who = tradeSeen.who }
    end
    tradeSeen = nil
  elseif event == "PLAYER_LOGOUT" then
    Ledger.ResolveUnsure()
    Ledger.FlushLoot(ns.db, now, true)   -- bara en skrivning i sparfilen, inget läses från spelet
  end
end)

-- Rättar det som loggades fel före 0.20.1, på alla karaktärer. Körs vid varje inloggning, eftersom gamla poster kan komma från
-- de andra kontona efteråt; db.mailFixedAt är första gången, och nyare poster lämnas i fred.
--   "Mail received" utan avsändare kunde vara loot, försäljning eller riktig post: blir "Other" (e.was = det gamla).
--   "Mail sent" utan mottagare kunde på samma sätt vara ett köp: blir "Other spending".
--   Guld till en egen karaktär vars namn skrevs med andra versaler (före 0.23.4) är en flytt. Portot, 30 koppar per
--   bilaga, är fortfarande en utgift.
--   Ett okänt föremål sparades som nummer 0.
-- Belopp, tid och löpnummer ändras aldrig, så summan och synken påverkas inte. Returnerar antal poster som bytte sort.
Ledger.MAX_POSTAGE = 360
function Ledger.Tidy(db, now)
  db.mailFixedAt = db.mailFixedAt or now
  local n, seen = 0, {}
  local function own(name)
    if seen[name] == nil then seen[name] = Ledger.OwnKey(db, name) or false end
    return seen[name]
  end
  for _, key in ipairs(Log.Keys(db, "ledger")) do
    for _, e in ipairs(Log.List(db, "ledger", key)) do
      if e.item == 0 then e.item = nil end
      if (e.type == "MI" or e.type == "MO") and not e.who and not e.item and not e.name and e.t < db.mailFixedAt then
        e.type, e.was = e.type == "MI" and "OI" or "OO", e.type
        n = n + 1
      elseif e.type == "MO" and e.who then
        local own = own(e.who)
        if own then
          e.who = own
          if (e.copper or 0) < -Ledger.MAX_POSTAGE then e.type, e.was = "XO", "MO"; n = n + 1 end
        end
      end
    end
  end
  return n
end

ns:On("Login", function()
  loginAt = ns.Now()
  installHooks()
  Ledger.Tidy(ns.db, ns.Now())
  if C_Timer and C_Timer.After then
    C_Timer.After(3, function()
      local cur = plain(call(GetMoney))
      if type(cur) == "number" and cur > 0 and not last then last = cur end
    end)
  end
end)
ns:On("Tick", function()
  local db = ns.db
  if not db then return end
  local now = ns.Now()
  -- en hink från en tidigare session (eller en annan karaktär på kontot) skrivs direkt
  local b = db.lootBucket
  if b and (b.key ~= ns.PlayerKey() or now - b.t >= Ledger.LOOT_BUCKET) then
    if Ledger.FlushLoot(db, now, true) then ns:Fire("DataChanged") end
  end
  if not Ledger.pruned then Ledger.pruned = true; Log.Prune(db, "ledger", now) end
end)
