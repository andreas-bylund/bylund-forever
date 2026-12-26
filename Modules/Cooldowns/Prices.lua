local ADDON, root = ...
local ns = root.CD   -- modulens namnrymd (Modules\Module.lua); koden nedan kommer från CraftCooldowns
-- Prices: vinsten för en cooldown med priser från Auctionator (PLAN.md §5.3). Bara det stabila API:t
-- Auctionator.API.v1, alltid via pcall; utan Auctionator ger allt nil och UI:t visar "-".
-- Recept i datan: spells[i] = { spellID, namn, sekunder, produkt-itemID, antal, { reagens, antal, ... } }.
local L = ns.L
local Prices = {}
ns.Prices = Prices

Prices.CALLER = ADDON
Prices.AH_CUT = 0.05
Prices.DAY = 86400

local function api()
  local a = _G.Auctionator
  a = type(a) == "table" and type(a.API) == "table" and a.API.v1
  return type(a) == "table" and type(a.GetAuctionPriceByItemID) == "function" and a or nil
end

function Prices.Available() return api() ~= nil end

local function call(fn, itemID)
  if type(fn) ~= "function" then return nil end
  local ok, v = pcall(fn, Prices.CALLER, itemID)
  if ok and type(v) == "number" then return v end
  return nil
end

-- Pris i koppar, ålder i dagar (nil = okänd/färsk saknas), källa "ah" | "vendor".
function Prices.Item(itemID)
  local a = api()
  if not a or not itemID then return nil end
  local p = call(a.GetAuctionPriceByItemID, itemID)
  if p then return p, call(a.GetAuctionAgeByItemID, itemID), "ah" end
  p = call(a.GetVendorPriceByItemID, itemID)
  if p then return p, nil, "vendor" end
  return nil
end

-- Vinst per dag: högst en cooldown per dag räknas.
function Prices.PerDay(profit, sec)
  if not profit then return nil end
  local days = math.max((sec or Prices.DAY) / Prices.DAY, 1)
  return math.floor(profit / days + 0.5)
end

local function cut()
  local db = ns.db
  return (not db or db.settings.ahCut ~= false) and (1 - Prices.AH_CUT) or 1
end

Prices.Cut = cut

-- Ett recept: { spellID, name, item, sec, sell, cost, profit, perDay, missing = { itemID, ... }, age }. nil om
-- spellen inte skapar något föremål. profit och perDay är nil om något pris saknas. perDay = vinsten delad med
-- cooldownens längd i dagar, men högst en gång per dag (en 1 h-cooldown räknas inte 24 gånger).
function Prices.Recipe(spell)
  if not spell or not spell[4] then return nil end
  local r = { spellID = spell[1], name = (spell[2] or ""):gsub("^Transmute: ", ""), item = spell[4], sec = spell[3],
    missing = {}, age = nil }
  local function seen(age) if age and (not r.age or age > r.age) then r.age = age end end
  local p, age = Prices.Item(spell[4])
  if p then r.sell = math.floor(p * (spell[5] or 1) * cut()); seen(age) else r.missing[#r.missing + 1] = spell[4] end
  r.cost = 0
  local reag = spell[6] or {}
  for i = 1, #reag - 1, 2 do
    local rp, rage = Prices.Item(reag[i])
    if rp then r.cost = r.cost + rp * reag[i + 1]; seen(rage) else r.missing[#r.missing + 1] = reag[i] end
  end
  if #r.missing == 0 then
    r.profit = r.sell - r.cost
    r.perDay = Prices.PerDay(r.profit, r.sec)
  end
  return r
end

-- Recepten karaktären kan i gruppen. guess = true när det inte är känt (alla recept tas med).
function Prices.KnownSpells(def, cd, isPlayer)
  if #def.spells <= 1 then return def.spells, false end
  local set
  if type(cd and cd.known) == "table" and #cd.known > 0 then
    set = {}
    for _, id in ipairs(cd.known) do set[id] = true end
  elseif isPlayer and ns.Scanner then
    set = {}
    for _, s in ipairs(def.spells) do if ns.Scanner.IsKnown(s[1]) then set[s[1]] = true end end
    if next(set) == nil then set = nil end
  end
  if not set then return def.spells, true end
  local out = {}
  for _, s in ipairs(def.spells) do if set[s[1]] then out[#out + 1] = s end end
  return out, false
end

-- Dedicated Study: väntat värde = essenceCount (3, av 2-4) × snittpriset för essences i def.essences. Bara när
-- alla yrken är 300; annars höjer den ett yrke och ger inget guld (skillUp). maxed nil = okänt (guess).
function Prices.Essences(def, cd, isPlayer)
  local maxed, lowest
  if isPlayer and ns.Scanner and ns.Scanner.Tradeskills then maxed, lowest = ns.Scanner.Tradeskills() end
  if maxed == nil and cd then maxed = cd.maxed end
  local spell = def.spells[1]
  local r = { spellID = spell[1], name = def.name, sec = spell[3], missing = {}, essences = {}, cost = 0 }
  local sum, n = 0, 0
  for _, id in ipairs(def.essences) do
    local p, age = Prices.Item(id)
    r.essences[#r.essences + 1] = { item = id, price = p }
    if p then
      sum, n = sum + p, n + 1
      if age and (not r.age or age > r.age) then r.age = age end
    else
      r.missing[#r.missing + 1] = id
    end
  end
  if #r.missing == 0 and n > 0 then
    r.avg = sum / n
    r.sell = math.floor(r.avg * (def.essenceCount or 3) * cut())
    r.profit = r.sell
    r.perDay = Prices.PerDay(r.profit, r.sec)
  end
  local out = { list = { r }, guess = maxed == nil, maxed = maxed, lowest = lowest }
  if maxed == false then
    out.skillUp = true   -- ger +1 i ett yrke, inget guld
  else
    out.best = r.profit and r or nil
  end
  return out
end

-- Alla kända recept, mest guld per dag först (de utan pris sist), och det bästa med pris. nil utan Auctionator.
function Prices.ForEntry(e, isPlayer)
  if not Prices.Available() then return nil end
  if e.def.essences then return Prices.Essences(e.def, e.cd, isPlayer) end
  local spells, guess = Prices.KnownSpells(e.def, e.cd, isPlayer)
  local list = {}
  for _, s in ipairs(spells) do
    local r = Prices.Recipe(s)
    if r then list[#list + 1] = r end
  end
  if #list == 0 then return nil end
  table.sort(list, function(a, b)
    if (a.profit ~= nil) ~= (b.profit ~= nil) then return a.profit ~= nil end
    if a.perDay and a.perDay ~= b.perDay then return a.perDay > b.perDay end
    if a.profit and a.profit ~= b.profit then return a.profit > b.profit end
    return a.spellID < b.spellID
  end)
  return { list = list, best = list[1].profit and list[1] or nil, guess = guess }
end

-- "+45g20s" grönt, "-3g" rött. suffix (t.ex. "/day") läggs till i samma färg.
function Prices.Text(copper, suffix)
  local W = ns.W
  if not copper then return W.Colored("dim", "?") end
  local s = W.FormatMoney(math.abs(copper), true) .. (suffix or "")
  if copper > 0 then return W.Colored("good", "+" .. s) end
  if copper < 0 then return W.Colored("bad", "-" .. s) end
  return W.Colored("muted", s)
end

local function itemName(id)
  return ns.W.ItemName and ns.W.ItemName(id) or ("item:" .. tostring(id))
end

-- Tooltip för Dedicated Study: väntat värde, varje essence-pris och om yrkena är 300.
function Prices.EssenceTooltip(tt, e, isPlayer)
  local W = ns.W
  local p = Prices.Essences(e.def, e.cd, isPlayer)
  local r = p.list[1]
  local lo, hi = e.def.essenceMin or 2, e.def.essenceMax or 4
  tt:AddLine(" ")
  tt:AddLine(L.ESSENCE_HEAD, 1, 0.82, 0.25)
  if p.skillUp then
    local low = p.lowest and p.lowest.name and L.ESSENCE_LOWEST:format(p.lowest.name, p.lowest.rank) or ""
    tt:AddLine(L.ESSENCE_SKILLUP .. low, 0.9, 0.9, 0.9, true)
  elseif p.maxed then
    tt:AddLine(L.ESSENCE_MAXED, 0.9, 0.9, 0.9, true)
  else
    tt:AddLine(L.ESSENCE_UNKNOWN, 0.7, 0.7, 0.7, true)
  end
  local right
  if r.profit then
    right = ("%s  %s"):format(Prices.Text(r.profit), W.Colored("dim", L.ESSENCE_CALC:format(
      tostring(e.def.essenceCount or 3), W.FormatMoney(math.floor(r.avg), true))))
  else
    right = W.Colored("dim", L.PROFIT_MISSING:format(itemName(r.missing[1])))
  end
  local left = L.ESSENCE_EXPECTED:format(lo, hi)
  if tt.AddDoubleLine then tt:AddDoubleLine(left, right, 0.9, 0.9, 0.9, 1, 1, 1) else tt:AddLine(left .. ": " .. right) end
  for _, es in ipairs(r.essences) do
    local price = es.price and W.FormatMoney(es.price, true) or W.Colored("dim", "?")
    if tt.AddDoubleLine then tt:AddDoubleLine("   " .. itemName(es.item), price, 0.7, 0.7, 0.7, 1, 1, 1)
    else tt:AddLine("   " .. itemName(es.item) .. ": " .. price) end
  end
  if r.age and r.age >= 1 then tt:AddLine(L.PROFIT_AGE:format(r.age), 0.7, 0.7, 0.7) end
  tt:AddLine(L.ESSENCE_POOL_NOTE, 0.7, 0.7, 0.7, true)
end

-- Tooltip-sektionen för en rad i tabellen.
function Prices.AddTooltip(tt, e, isPlayer)
  local W = ns.W
  local makes = false
  for _, s in ipairs(e.def.spells) do if s[4] then makes = true end end
  if e.def.essences then
    if not Prices.Available() then tt:AddLine(" "); tt:AddLine(L.PROFIT_NO_SOURCE, 0.7, 0.7, 0.7, true); return end
    return Prices.EssenceTooltip(tt, e, isPlayer)
  end
  if not makes then return end   -- t.ex. Dedicated Study: skapar inget föremål, ingen vinst att visa
  tt:AddLine(" ")
  if not Prices.Available() then
    tt:AddLine(L.PROFIT_NO_SOURCE, 0.7, 0.7, 0.7, true)
    return
  end
  local p = Prices.ForEntry(e, isPlayer)
  if not p then return end
  tt:AddLine(ns.db.settings.ahCut ~= false and L.PROFIT_HEAD_CUT or L.PROFIT_HEAD, 1, 0.82, 0.25)
  local oldest
  for i, r in ipairs(p.list) do
    if i > 8 then break end
    local right
    if r.profit then
      right = ("%s  %s  %s"):format(Prices.Text(r.perDay, L.PER_DAY), Prices.Text(r.profit),
        W.Colored("dim", ("(%s - %s)"):format(W.FormatMoney(r.sell, true), W.FormatMoney(r.cost, true))))
    else
      right = W.Colored("dim", L.PROFIT_MISSING:format(itemName(r.missing[1])))
    end
    if tt.AddDoubleLine then tt:AddDoubleLine(r.name, right, 0.9, 0.9, 0.9, 1, 1, 1)
    else tt:AddLine(r.name .. ": " .. right) end
    if r.age and (not oldest or r.age > oldest) then oldest = r.age end
  end
  tt:AddLine(L.PROFIT_PERDAY_NOTE, 0.7, 0.7, 0.7, true)
  if oldest and oldest >= 1 then tt:AddLine(L.PROFIT_AGE:format(oldest), 0.7, 0.7, 0.7) end
  if p.guess then tt:AddLine(L.PROFIT_GUESS, 0.7, 0.7, 0.7, true) end
end
