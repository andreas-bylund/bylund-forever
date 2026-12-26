local ADDON, ns = ...
-- Gear: vad varje karaktär har på sig, på alla konton.
--   dataset "gear" (bild): { list = { { slot = platsens nummer, item = föremål, link = "item:..." med förtrollning, ilvl }, ... } }
-- Läses vid inloggning och när något byts (PLAYER_EQUIPMENT_CHANGED). Länken räcker för spelets egen tooltip, med
-- förtrollningar och allt, även på ett annat konto. Skjorta och tabard läses inte.
local Store, Snap, W = ns.Store, ns.Snap, ns.W
local Gear = {}
ns.Gear = Gear

-- Platserna i två spalter, som i spelets eget fönster: { nummer, texten i Locale, bilden för en tom plats }.
Gear.LEFT = { { 1, "HEAD", "Head" }, { 2, "NECK", "Neck" }, { 3, "SHOULDER", "Shoulder" }, { 15, "BACK", "Chest" }, { 5, "CHEST", "Chest" },
  { 9, "WRIST", "Wrists" }, { 10, "HANDS", "Hands" }, { 6, "WAIST", "Waist" }, { 7, "LEGS", "Legs" } }
Gear.RIGHT = { { 8, "FEET", "Feet" }, { 11, "FINGER", "Finger" }, { 12, "FINGER", "Finger" }, { 13, "TRINKET", "Trinket" }, { 14, "TRINKET", "Trinket" },
  { 16, "MAINHAND", "MainHand" }, { 17, "OFFHAND", "SecondaryHand" }, { 18, "RANGED", "Ranged" } }
Gear.SLOTS = {}
for _, col in ipairs({ Gear.LEFT, Gear.RIGHT }) do for _, s in ipairs(col) do Gear.SLOTS[#Gear.SLOTS + 1] = s[1] end end
local MAINHAND, OFFHAND, RANGED = 16, 17, 18

-- ---------------------------------------------------------------- lagring:  "plats/nivå/länken utan item: och tomt slut,..."
local function itemOf(link) return tonumber(link:match("^item:(%d+)")) end
local function encode(rec)
  local parts = {}
  for i, g in ipairs(rec.list or {}) do
    parts[i] = Store.Num(g.slot) .. "/" .. Store.Num(g.ilvl) .. "/" .. (g.link:gsub("^item:", ""):gsub("[,/\n]", ""))
  end
  return table.concat(parts, ",")
end
local function decode(payload)
  local list = {}
  for part in payload:gmatch("[^,]+") do
    local f = Store.Split(part, "/", 3)
    local slot, link = tonumber(f[1]), f[3] and "item:" .. f[3]
    local item = link and itemOf(link)
    if slot and item then list[#list + 1] = { slot = slot, ilvl = tonumber(f[2]), link = link, item = item } end
  end
  return { list = list }
end
Store.Register({ name = "gear", kind = "snap", encode = encode, decode = decode })

-- ---------------------------------------------------------------- läsa ur spelet
local function call(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, v = pcall(fn, ...)
  if not ok or (issecretvalue and issecretvalue(v)) then return nil end
  return v
end

local function level(link)
  local v = tonumber(call(C_Item and C_Item.GetDetailedItemLevelInfo or GetDetailedItemLevelInfo, link))
  return v and v > 0 and v or nil
end

-- { { slot, item, link, ilvl }, ... }, eller nil när spelet inte har laddat alla föremål än.
function Gear.Read()
  if type(GetInventoryItemLink) ~= "function" then return nil end
  local list = {}
  for _, slot in ipairs(Gear.SLOTS) do
    local link = call(GetInventoryItemLink, "player", slot)
    link = type(link) == "string" and link:match("(item:%d[^|]*)")
    if link then
      link = link:gsub(":+$", "")
      list[#list + 1] = { slot = slot, item = itemOf(link), link = link, ilvl = level(link) }
    elseif call(GetInventoryItemID, "player", slot) then return nil end
  end
  return list
end

-- changed = spelaren bytte något. Annars (inloggningen) sparas en helt tom läsning inte över en riktig.
Gear.TRIES = 5
local tries = 0
function Gear.Scan(changed)
  local db = ns.db
  if not db then return false end
  local list = Gear.Read()
  if not list then
    tries = tries + 1
    if tries <= Gear.TRIES then ns.Debounce("GearAgain", 3, function() Gear.Scan(changed) end) end
    return false
  end
  tries = 0
  local key = ns.PlayerKey()
  local old, rec = Snap.Get(db, "gear", key), { list = list }
  if old and ((#list == 0 and not changed) or encode(old) == encode(rec)) then return false end
  Snap.Put(db, "gear", key, rec, ns.Now())
  if ns.Comm then ns.Comm.Push(Snap.Line("gear", key, rec)) end
  ns:Fire("DataChanged")
  return true
end

-- ---------------------------------------------------------------- frågor
local function twoHanded(item)
  if not (C_Item and C_Item.GetItemInfoInstant) then return false end
  local r = { pcall(C_Item.GetItemInfoInstant, item) }
  return r[1] and r[5] == "INVTYPE_2HWEAPON"
end

-- Karaktärens utrustning: { bySlot = { [plats] = posten }, n = antal, level = snittet, empty = antal tomma platser },
-- eller nil när den aldrig är läst. Andra handen räknas inte som tom med ett tvåhandsvapen, och avståndsplatsen aldrig
-- (alla klasser har inget där).
function Gear.Of(db, key)
  local rec = Snap.Get(db, "gear", key)
  if not rec then return nil end
  local g = { bySlot = {}, n = 0, empty = 0 }
  local sum, known = 0, 0
  for _, e in ipairs(rec.list or {}) do
    g.bySlot[e.slot], g.n = e, g.n + 1
    if e.ilvl then sum, known = sum + e.ilvl, known + 1 end
  end
  g.level = known > 0 and sum / known or nil
  local main = g.bySlot[MAINHAND]
  g.twoHanded = main ~= nil and twoHanded(main.item)
  for _, slot in ipairs(Gear.SLOTS) do
    if not g.bySlot[slot] and slot ~= RANGED and not (slot == OFFHAND and g.twoHanded) then g.empty = g.empty + 1 end
  end
  return g
end

-- ---------------------------------------------------------------- händelser
local f = CreateFrame("Frame")
Gear.failedEvents = W.RegisterEvents(f, { "PLAYER_EQUIPMENT_CHANGED" })
f:SetScript("OnEvent", function()
  if ns.db then ns.Debounce("Gear", 2, function() tries = 0; Gear.Scan(true) end) end
end)
ns:On("Login", function()
  if C_Timer and C_Timer.After then C_Timer.After(7, function() tries = 0; Gear.Scan() end) end
end)
ns:On("Reset", function() Gear.Scan() end)
