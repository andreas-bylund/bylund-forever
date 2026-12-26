local ADDON, ns = ...
-- Inventory: vad varje karaktär har, per plats. Fyra ögonblicksbilder per karaktär:
--   inv_bags  väskorna (läses löpande)          inv_bank  banken (läses när den är öppen)
--   inv_mail  posten (läses när den är öppen)   inv_ah    egna auktioner som ligger ute (läses när AH är öppet)
-- Bilden: { items = { [itemID] = { n = antal som går att sälja, b = antal som är bundna } }, exp = när det första
-- brevet med föremål går ut (bara inv_mail) }. På tråden: "exp|id:n:b,id:n,...".
-- Bundna föremål räknas i antal men är värda 0 (de går inte att sälja på AH). Värdet räknas vid visning med
-- Prices.Of, alltså med det inloggade kontots priser.
-- Väskorna ändras hela tiden när man spelar, och en bild är ett tiotal meddelanden: de andra kontona får väskorna
-- högst var femte minut. Bank, post och AH skickas efter några sekunder.
local Store, Snap = ns.Store, ns.Snap
local Inv = {}
ns.Inventory = Inv
Inv.LOCS = { "bags", "bank", "mail", "ah" }
Inv.PUSH = { bags = 300, bank = 10, mail = 10, ah = 10 }
Inv.MAIL_WARN = 3 * 86400

-- ---------------------------------------------------------------- lagring
local function encode(rec)
  local ids, parts = {}, {}
  for id in pairs(rec.items or {}) do ids[#ids + 1] = id end
  table.sort(ids)
  for i, id in ipairs(ids) do
    local it = rec.items[id]
    parts[i] = (it.b or 0) > 0 and ("%d:%d:%d"):format(id, it.n or 0, it.b) or ("%d:%d"):format(id, it.n or 0)
  end
  return (rec.exp and ("%d"):format(rec.exp) or "") .. "|" .. table.concat(parts, ",")
end
local function decode(payload)
  local exp, list = payload:match("^([^|]*)|(.*)$")
  if not exp then return nil end
  local rec = { items = {}, exp = tonumber(exp) }
  for part in list:gmatch("[^,]+") do
    local id, n, b = part:match("^(%d+):(%d+):?(%d*)$")
    if not id then return nil end
    rec.items[tonumber(id)] = { n = tonumber(n), b = tonumber(b) or 0 }
  end
  return rec
end
for _, loc in ipairs(Inv.LOCS) do
  Store.Register({ name = "inv_" .. loc, kind = "snap", encode = encode, decode = decode })
end
Inv.Encode, Inv.Decode = encode, decode

local function same(a, b)
  if not a or not b then return false end
  if (a.exp ~= nil) ~= (b.exp ~= nil) then return false end
  if a.exp and math.abs(a.exp - b.exp) > 7200 then return false end   -- dagar kvar räknas om vid varje läsning
  for id, it in pairs(a.items) do
    local o = b.items[id]
    if not o or o.n ~= it.n or (o.b or 0) ~= (it.b or 0) then return false end
  end
  for id in pairs(b.items) do if not a.items[id] then return false end end
  return true
end

-- Sparar en ny bild om den skiljer sig från den förra. Returnerar true om något ändrades.
function Inv.Save(db, key, loc, items, exp, now)
  local ds = "inv_" .. loc
  local rec = { items = items, exp = exp }
  if same(Snap.Get(db, ds, key), rec) then return false end
  Snap.Put(db, ds, key, rec, now)
  if ns.Comm and db == ns.db and key == ns.PlayerKey() then
    ns.Debounce("InvPush_" .. loc, Inv.PUSH[loc] or 10, function()
      local cur = Snap.Get(ns.db, ds, key)
      if cur then ns.Comm.Push(Snap.Line(ds, key, cur)) end
    end)
  end
  ns.Debounce("InvChanged", 0.5, function() ns:Fire("DataChanged") end)
  return true
end

-- ---------------------------------------------------------------- läsa ur spelet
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
local function add(items, id, count, bound)
  id, count = tonumber(plain(id)), tonumber(plain(count)) or 1
  if not id or count <= 0 then return end
  local it = items[id]
  if not it then it = { n = 0, b = 0 }; items[id] = it end
  if bound then it.b = it.b + count else it.n = it.n + count end
end

local function scanContainers(list)
  local items = {}
  if not (C_Container and C_Container.GetContainerNumSlots) then return nil end
  for _, bag in ipairs(list) do
    for slot = 1, tonumber((call(C_Container.GetContainerNumSlots, bag))) or 0 do
      local info = call(C_Container.GetContainerItemInfo, bag, slot)
      if type(info) == "table" then add(items, info.itemID, info.stackCount, info.isBound == true) end
    end
  end
  return items
end

function Inv.BagContainers()
  local list = {}
  for bag = 0, tonumber(NUM_TOTAL_EQUIPPED_BAG_SLOTS) or tonumber(NUM_BAG_SLOTS) or 4 do list[#list + 1] = bag end
  return list
end

-- Forever har retails bankflikar (Enum.BagIndex.CharacterBankTab_1 = behållare 6, sett i spelet 2026-10-10);
-- den gamla banken (-1 och bankväskorna) som reserv.
function Inv.BankContainers()
  local list = {}
  local B = Enum and Enum.BagIndex
  if B and B.CharacterBankTab_1 then
    for i = 1, 6 do
      local id = B["CharacterBankTab_" .. i]
      if id then list[#list + 1] = id end
    end
  else
    list[1] = tonumber(BANK_CONTAINER) or -1
    local first = (tonumber(NUM_BAG_SLOTS) or 4) + 1
    for bag = first, first + (tonumber(NUM_BANKBAGSLOTS) or 7) - 1 do list[#list + 1] = bag end
  end
  return list
end

local open = {}

function Inv.ScanBags()
  local items = ns.db and scanContainers(Inv.BagContainers())
  if items then return Inv.Save(ns.db, ns.PlayerKey(), "bags", items, nil, ns.Now()) end
end

function Inv.ScanBank()
  if not open.bank or not ns.db then return end
  local items = scanContainers(Inv.BankContainers())
  if items then return Inv.Save(ns.db, ns.PlayerKey(), "bank", items, nil, ns.Now()) end
end

function Inv.ScanMail()
  if not open.mail or not ns.db or type(GetInboxNumItems) ~= "function" then return end
  -- GetInboxNumItems ger två värden (i lådan, totalt): bara det första, annars läser tonumber det andra som talbas
  local count = tonumber((call(GetInboxNumItems)))
  if not count then return end
  local now = ns.Now()
  local items, exp = {}, nil
  for i = 1, count do
    local _, _, _, _, _, cod, daysLeft, hasItem = call(GetInboxHeaderInfo, i)
    hasItem, daysLeft, cod = tonumber(plain(hasItem)), tonumber(plain(daysLeft)), tonumber(plain(cod)) or 0
    if hasItem and hasItem > 0 and cod == 0 then   -- postförskott är inte mitt förrän det är betalt
      for a = 1, tonumber(ATTACHMENTS_MAX_RECEIVE) or 16 do
        local name, id, _, n = call(GetInboxItem, i, a)
        if plain(name) then add(items, id, n, false) end
      end
      if daysLeft then
        local at = math.floor((now + daysLeft * 86400) / 3600) * 3600
        if not exp or at < exp then exp = at end
      end
    end
  end
  return Inv.Save(ns.db, ns.PlayerKey(), "mail", items, exp, now)
end

function Inv.ScanAuctions()
  if not open.ah or not ns.db or not (C_AuctionHouse and C_AuctionHouse.GetNumOwnedAuctions) then return end
  local count = tonumber((call(C_AuctionHouse.GetNumOwnedAuctions)))
  if not count then return end
  local items = {}
  for i = 1, count do
    local info = call(C_AuctionHouse.GetOwnedAuctionInfo, i)
    -- status 0 = ligger ute; 1 = såld (då är det guld som väntar, inget föremål)
    if type(info) == "table" and (info.status == nil or info.status == 0) then
      add(items, info.itemKey and info.itemKey.itemID, info.quantity, false)
    end
  end
  return Inv.Save(ns.db, ns.PlayerKey(), "ah", items, nil, ns.Now())
end

-- ---------------------------------------------------------------- frågor
local function wanted(db, scope, key)
  if not scope then return true end
  if scope.key then return key == scope.key end
  local ch = Snap.Get(db, "char", key)
  return ch ~= nil and ch.account == scope.account
end

-- Ett föremål per rad, summerat över det valda: { id, item, total, free, bound, by = { [plats] = antal },
-- holders = { [karaktär] = antal }, unit, source, value }. filter = { scope, loc, search, nameOf = fn(itemID), worn }.
-- worn = ta med det karaktärerna har på sig (Gear.lua), som plats "worn" utan värde.
function Inv.Rows(db, filter)
  filter = filter or {}
  local rows, out = {}, {}
  for _, loc in ipairs(Inv.LOCS) do
    if not filter.loc or filter.loc == "all" or filter.loc == loc then
      for key, rec in pairs(Snap.All(db, "inv_" .. loc)) do
        if wanted(db, filter.scope, key) then
          for id, it in pairs(rec.items or {}) do
            local r = rows[id]
            if not r then
              r = { id = id, item = id, total = 0, free = 0, bound = 0, by = {}, holders = {} }
              rows[id] = r
            end
            local n = (it.n or 0) + (it.b or 0)
            r.total, r.free, r.bound = r.total + n, r.free + (it.n or 0), r.bound + (it.b or 0)
            r.by[loc] = (r.by[loc] or 0) + n
            r.holders[key] = (r.holders[key] or 0) + n
          end
        end
      end
    end
  end
  if filter.worn and (not filter.loc or filter.loc == "all" or filter.loc == "worn") then
    for key, rec in pairs(Snap.All(db, "gear")) do
      if wanted(db, filter.scope, key) then
        for _, g in ipairs(rec.list or {}) do
          local r = rows[g.item] or { id = g.item, item = g.item, total = 0, free = 0, bound = 0, by = {}, holders = {} }
          rows[g.item] = r
          r.total, r.by.worn = r.total + 1, (r.by.worn or 0) + 1
          r.holders[key] = (r.holders[key] or 0) + 1
        end
      end
    end
  end
  local search = filter.search and filter.search ~= "" and filter.search:lower() or nil
  for id, r in pairs(rows) do
    local keep = true
    if search then
      local name = filter.nameOf and filter.nameOf(id) or ""
      keep = name:lower():find(search, 1, true) ~= nil or tostring(id) == search
    end
    if keep then
      r.unit, r.source = ns.Prices.Of(id)
      r.value = (r.unit or 0) * r.free
      out[#out + 1] = r
    end
  end
  return out
end

-- Summan för det valda: värde, antal olika föremål.
function Inv.Value(db, scope)
  local sum, n = 0, 0
  for _, r in ipairs(Inv.Rows(db, { scope = scope })) do sum, n = sum + r.value, n + 1 end
  return sum, n
end

-- Karaktärer med brev som innehåller föremål och går ut inom `within` sekunder: { { key, exp }, ... } snarast först.
function Inv.Expiring(db, now, within)
  local out = {}
  for key, rec in pairs(Snap.All(db, "inv_mail")) do
    if rec.exp and next(rec.items or {}) and rec.exp - now <= (within or Inv.MAIL_WARN) and not (db.hidden and db.hidden[key]) then
      out[#out + 1] = { key = key, exp = rec.exp }
    end
  end
  table.sort(out, function(a, b) return a.exp < b.exp end)
  return out
end

function Inv.WarnMail()
  local db = ns.db
  if not db or not db.settings.mailWarn then return 0 end
  local now = ns.Now()
  local list = Inv.Expiring(db, now)
  if #list == 0 then return 0 end
  local parts = {}
  for i, e in ipairs(list) do
    local left = e.exp - now
    parts[i] = left <= 0 and ns.L.MAIL_EXPIRED:format(e.key) or ns.L.MAIL_EXPIRES:format(e.key, ns.Store.FormatRemaining(left) or "?")
  end
  ns.Print(ns.L.MAIL_WARN:format(table.concat(parts, ", ")))
  return #list
end

-- ---------------------------------------------------------------- händelser
local f = CreateFrame("Frame")
Inv.failedEvents = ns.W.RegisterEvents(f, { "BAG_UPDATE_DELAYED", "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "PLAYERBANKSLOTS_CHANGED",
  "MAIL_SHOW", "MAIL_CLOSED", "PLAYER_INTERACTION_MANAGER_FRAME_HIDE", "MAIL_INBOX_UPDATE", "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "OWNED_AUCTIONS_UPDATED" })
f:SetScript("OnEvent", function(self, event, kind)
  if not ns.db then return end
  if event == "BAG_UPDATE_DELAYED" then
    ns.Debounce("InvBags", 2, function() Inv.ScanBags(); Inv.ScanBank() end)
  elseif event == "BANKFRAME_OPENED" then
    open.bank = true
    ns.Debounce("InvBank", 0.5, Inv.ScanBank)
  elseif event == "PLAYERBANKSLOTS_CHANGED" then
    ns.Debounce("InvBank", 0.5, Inv.ScanBank)
  elseif event == "BANKFRAME_CLOSED" then
    open.bank = nil
  elseif event == "MAIL_SHOW" then
    open.mail = true
  elseif event == "MAIL_INBOX_UPDATE" then
    ns.Debounce("InvMail", 1, Inv.ScanMail)
  elseif event == "MAIL_CLOSED" or (event == "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" and kind == ns.Ledger.MAIL_INTERACTION) then
    open.mail = nil  -- ingen läsning här: en stängd inkorg kan svara 0 brev och då skulle bilden tömmas
  elseif event == "AUCTION_HOUSE_SHOW" then
    open.ah = true
    -- be om listan med egna auktioner en gång per besök (Auctionator och AH-fönstret gör det bara på sina egna flikar)
    if C_Timer and C_Timer.After and C_AuctionHouse and C_AuctionHouse.QueryOwnedAuctions then
      C_Timer.After(1.5, function() if open.ah then pcall(C_AuctionHouse.QueryOwnedAuctions, {}) end end)
    end
  elseif event == "OWNED_AUCTIONS_UPDATED" then
    ns.Debounce("InvAH", 1, Inv.ScanAuctions)
  elseif event == "AUCTION_HOUSE_CLOSED" then
    open.ah = nil
  end
end)
Inv.open = open

ns:On("Login", function()
  if C_Timer and C_Timer.After then
    C_Timer.After(5, function() Inv.ScanBags() end)
    C_Timer.After(12, function() Inv.WarnMail() end)
  end
end)
ns:On("Reset", function() Inv.ScanBags() end)
