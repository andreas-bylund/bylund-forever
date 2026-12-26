local ADDON, ns = ...
-- ItemTip: raderna i spelets egna föremålstooltips om vilka karaktärer som har föremålet (Inventory.lua), på alla konton:
--     Bylund Druid        40  (bags 30, bank 10)
--     Total               52
-- Under dem: vilka som kan tillverka föremålet, eller för ett receptföremål vilka som kan det och vilka som har yrket men
-- inte har lärt sig det (Recipes.lua).
-- Går att stänga av var för sig under Settings (db.settings.itemTip, craftTip). Tooltips ritas om ofta, så antalen ligger i ett index
-- (föremål -> karaktärer) som byggs vid behov och glöms när något ändras.
local W, L, Snap = ns.W, ns.L, ns.Snap
local ItemTip = {}
ns.ItemTip = ItemTip
ItemTip.MAX = 8                       -- så många karaktärer visas, sedan "... and 5 more"
ItemTip.NAMES = 4                     -- så många namn på raden om vem som kan tillverka det
ItemTip.SKIP = { [6948] = true }      -- Hearthstone: alla har den

local index
function ItemTip.Clear() index = nil end

local function build(db)
  local out = {}
  for _, loc in ipairs(ns.Inventory.LOCS) do
    for key, rec in pairs(Snap.All(db, "inv_" .. loc)) do
      for id, it in pairs(rec.items or {}) do
        local n = (it.n or 0) + (it.b or 0)
        if n > 0 then
          local chars = out[id]
          if not chars then chars = {}; out[id] = chars end
          local h = chars[key]
          if not h then h = { key = key, n = 0, by = {} }; chars[key] = h end
          h.n, h.by[loc] = h.n + n, n
        end
      end
    end
  end
  for key, rec in pairs(Snap.All(db, "gear")) do
    for _, g in ipairs(rec.list or {}) do
      local chars = out[g.item] or {}
      out[g.item] = chars
      local h = chars[key] or { key = key, n = 0, by = {} }
      chars[key] = h
      h.n, h.by.worn = h.n + 1, (h.by.worn or 0) + 1
    end
  end
  return out
end

-- Vilka som har föremålet: { { key, n, by = { [plats] = antal } }, ... } (den inloggade först, sedan flest först), summan.
function ItemTip.Holders(db, id)
  index = index or build(db)
  local list, total, me = {}, 0, ns.PlayerKey()
  for _, h in pairs(index[id] or {}) do list[#list + 1] = h; total = total + h.n end
  table.sort(list, function(a, b)
    if (a.key == me) ~= (b.key == me) then return a.key == me end
    if a.n ~= b.n then return a.n > b.n end
    return a.key < b.key
  end)
  return list, total
end

-- "40  (bags 30, bank 10)", eller "40  (bank)" när allt ligger på ett ställe.
function ItemTip.Text(h)
  local parts = {}
  local function part(loc) if h.by[loc] then parts[#parts + 1] = { L["TIP_LOC_" .. loc], h.by[loc] } end end
  part("worn")
  for _, loc in ipairs(ns.Inventory.LOCS) do part(loc) end
  for i, p in ipairs(parts) do parts[i] = #parts > 1 and (p[1] .. " " .. p[2]) or p[1] end
  return h.n .. W.Colored("dim", "  (" .. table.concat(parts, ", ") .. ")")
end

-- Lägger till raderna. Returnerar antalet karaktärer som har föremålet.
function ItemTip.Add(tt, id)
  local db = ns.db
  if not db or not db.settings.itemTip or ItemTip.off or not id or ItemTip.SKIP[id] then return 0 end
  local list, total = ItemTip.Holders(db, id)
  if #list == 0 then return 0 end
  tt:AddLine(" ")
  for i = 1, math.min(ItemTip.MAX, #list) do
    local h = list[i]
    local ch = Snap.Get(db, "char", h.key)
    tt:AddDoubleLine(ns.UI_Characters.ClassColor(ch and ch.class) .. h.key .. "|r", ItemTip.Text(h), 1, 1, 1, 1, 1, 1)
  end
  if #list > ItemTip.MAX then tt:AddLine(L.IT_MORE:format(#list - ItemTip.MAX), 0.6, 0.6, 0.6) end
  if #list > 1 then tt:AddDoubleLine(L.IT_TOTAL, tostring(total), 0.6, 0.6, 0.6, 1, 1, 1) end
  return #list
end

-- "Bylund Priest 300, Bylund Druid 236 ... and 2 more" efter en rubrik. Ett par rader namn räcker.
local function names(tt, label, list, role)
  if #list == 0 then return 0 end
  local parts = {}
  for i = 1, math.min(ItemTip.NAMES, #list) do parts[i] = ns.UI_Recipes.CharName(list[i].key) .. W.Colored("dim", " " .. list[i].rank) end
  if #list > ItemTip.NAMES then parts[#parts + 1] = W.Colored("dim", L.IT_MORE:format(#list - ItemTip.NAMES)) end
  tt:AddLine(W.Colored(role, label .. ": ") .. table.concat(parts, ", "), 1, 1, 1, true)
  return 1
end

-- Vem som kan tillverka det, eller lära sig det. Returnerar antalet rader (utan den tomma först).
function ItemTip.AddCraft(tt, id)
  local db = ns.db
  if not db or not db.settings.craftTip or ItemTip.off or not id or not ns.UI.TabOn("recipes") then return 0 end
  local prof, known, lacks = ns.Recipes.Teaches(db, id)
  local makers, seen = {}, {}
  if not prof then
    for _, r in ipairs(ns.Recipes.Index(db).byOut[id] or {}) do
      for _, w in ipairs(r.who) do if not seen[w.key] then seen[w.key] = true; makers[#makers + 1] = w end end
    end
  end
  if #makers == 0 and not (prof and #known + #lacks > 0) then return 0 end
  tt:AddLine(" ")
  if not prof then return names(tt, L.TIP_CRAFT, makers, "good") end
  return names(tt, L.TIP_KNOWN, known, "good") + names(tt, L.TIP_LEARN, lacks, "warn")
end

-- ---------------------------------------------------------------- spelet
local function onItem(tt, data)
  if tt ~= GameTooltip and tt ~= ItemRefTooltip then return end   -- inte jämförelserutorna bredvid
  local id = type(data) == "table" and data.id or nil
  if issecretvalue and issecretvalue(id) then return end
  id = tonumber(id)
  if id then pcall(ItemTip.Add, tt, id); pcall(ItemTip.AddCraft, tt, id) end   -- ett fel här får aldrig förstöra spelets egen tooltip
end

function ItemTip.Hook()
  if ItemTip.hooked then return end
  if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    ItemTip.hooked = pcall(TooltipDataProcessor.AddTooltipPostCall, Enum.TooltipDataType.Item, onItem)
  end
end

ns:On("Login", ItemTip.Hook)
ns:On("DataChanged", ItemTip.Clear)
ns:On("Reset", ItemTip.Clear)
