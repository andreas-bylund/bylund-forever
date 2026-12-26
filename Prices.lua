local ADDON, ns = ...
-- Prices: vad ett föremål är värt. Auctionators senaste pris (Auctionator.API.v1, alltid via pcall), annars vad en
-- handlare betalar. Priserna är det inloggade kontots egna: varje konto värderar med sin egen Auctionator-data.
--   Prices.Of(itemID) -> koppar per styck (eller nil), källa "ah" | "vendor" | nil
-- Svaren sparas i fem minuter (och glöms när AH stängs, då Auctionator kan ha nya priser).
local Prices = {}
ns.Prices = Prices
Prices.CALLER = ADDON
Prices.KEEP = 300

local cache = {}

local function api()
  local a = _G.Auctionator
  a = type(a) == "table" and type(a.API) == "table" and a.API.v1
  return type(a) == "table" and type(a.GetAuctionPriceByItemID) == "function" and a or nil
end
function Prices.HasAuctionator() return api() ~= nil end

local function number(ok, v)
  if ok and type(v) == "number" and v > 0 then return v end
  return nil
end

function Prices.Vendor(itemID)
  if not (C_Item and C_Item.GetItemInfo) then return nil end
  local r = { pcall(C_Item.GetItemInfo, itemID) }
  return number(r[1], r[12])   -- sellPrice är det elfte värdet
end

function Prices.Of(itemID)
  if not itemID then return nil end
  local now = ns.Now()
  local c = cache[itemID]
  if c and now - c.at < Prices.KEEP then return c.price, c.source end
  local price, source
  local a = api()
  if a then
    price = number(pcall(a.GetAuctionPriceByItemID, Prices.CALLER, itemID))
    if price then source = "ah" end
  end
  if not price then
    price = Prices.Vendor(itemID)
    if price then source = "vendor" end
  end
  -- ett föremål som klienten inte hunnit läsa in har inget handlarpris än: prova igen snart i stället för i fem minuter
  cache[itemID] = { price = price, source = source, at = price and now or now - Prices.KEEP + 15 }
  return price, source
end

-- Hur gammalt Auctionators pris är, i dagar (0 = sett i dag). nil utan Auctionator eller utan pris.
function Prices.Age(itemID)
  local a = api()
  if not a or type(a.GetAuctionAgeByItemID) ~= "function" then return nil end
  local ok, v = pcall(a.GetAuctionAgeByItemID, Prices.CALLER, itemID)
  if ok and type(v) == "number" then return v end
  return nil
end

function Prices.Clear() cache = {} end

local f = CreateFrame("Frame")
ns.W.RegisterEvents(f, { "AUCTION_HOUSE_CLOSED" })
f:SetScript("OnEvent", function() Prices.Clear() end)
