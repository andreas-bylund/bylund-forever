local ADDON, ns = ...
-- Recipes: vilka yrken varje karaktär har, hur långt de har kommit och vilka recept den kan, på alla konton.
--   dataset "prof" (bild): { list = { { id = yrkets skillLine, name, rank, max }, ... } }   läses vid inloggning
--   dataset "rec_<yrke>" (bild, ett per yrke): { list = { { id = spell, out = föremål eller nil, qty, mats = { föremål, antal, ... } }, ... } }
-- Spelet lämnar bara ut recepten för yrket vars fönster är öppet, så de läses när spelaren öppnar det (TRADE_SKILL_*).
-- Ett dataset per yrke gör att ett nytt recept bara skickar om det yrket till de andra kontona. Namnen sparas inte:
-- spelet ger dem för alla spells. Samma läsning som Profession Export, som är sedd i spelet.
-- Ett yrke karaktären har slutat med tas bort ur "prof"; dess recept ligger kvar men räknas inte (Recipes.Of).
local Store, Snap, W = ns.Store, ns.Snap, ns.W
local Recipes = {}
ns.Recipes = Recipes

-- Yrkena som har recept, primära först. Örter, skinn och fiske har inga men syns bland yrkena.
Recipes.PROFESSIONS = { 171, 164, 333, 202, 165, 186, 197, 185, 129 }
local ICON = "Interface\\Icons\\"
Recipes.ICONS = { [171] = ICON .. "Trade_Alchemy", [164] = ICON .. "Trade_BlackSmithing", [333] = ICON .. "Trade_Engraving",
  [202] = ICON .. "Trade_Engineering", [165] = ICON .. "INV_Misc_ArmorKit_17", [186] = ICON .. "Trade_Mining",
  [197] = ICON .. "Trade_Tailoring", [185] = ICON .. "INV_Misc_Food_15", [129] = ICON .. "Spell_Holy_SealOfSacrifice",
  [182] = ICON .. "Trade_Herbalism", [393] = ICON .. "INV_Misc_Pelt_Wolf_01", [356] = ICON .. "Trade_Fishing" }
Recipes.CONFIRM = 5        -- s mellan två läsningar som måste säga samma sak innan något tas bort
local SECONDARY = { [185] = true, [129] = true, [356] = true }

-- ---------------------------------------------------------------- lagring
local function encodeProf(rec)
  local parts = {}
  for i, p in ipairs(rec.list or {}) do
    parts[i] = table.concat({ Store.Num(p.id), Store.Num(p.rank), Store.Num(p.max), Store.Esc(p.name) }, ":")
  end
  return table.concat(parts, ",")
end
local function decodeProf(payload)
  local list = {}
  for part in payload:gmatch("[^,]+") do
    local f = Store.Split(part, ":")
    if tonumber(f[1]) then
      list[#list + 1] = { id = tonumber(f[1]), rank = tonumber(f[2]) or 0, max = tonumber(f[3]) or 0, name = Store.Unesc(f[4]) }
    end
  end
  return { list = list }
end
-- "spell:föremål:antal:mat.antal.mat.antal,..."
local function encodeRec(rec)
  local parts = {}
  for i, r in ipairs(rec.list or {}) do
    parts[i] = table.concat({ Store.Num(r.id), Store.Num(r.out), Store.Num(r.qty), table.concat(r.mats or {}, ".") }, ":")
  end
  return table.concat(parts, ",")
end
local function decodeRec(payload)
  local list = {}
  for part in payload:gmatch("[^,]+") do
    local f = Store.Split(part, ":")
    if tonumber(f[1]) then
      local mats = {}
      for n in (f[4] or ""):gmatch("%d+") do mats[#mats + 1] = tonumber(n) end
      list[#list + 1] = { id = tonumber(f[1]), out = tonumber(f[2]), qty = tonumber(f[3]), mats = mats }
    end
  end
  return { list = list }
end
Store.Register({ name = "prof", kind = "snap", encode = encodeProf, decode = decodeProf })
local hasRecipes = {}
for _, id in ipairs(Recipes.PROFESSIONS) do
  hasRecipes[id] = true
  Store.Register({ name = "rec_" .. id, kind = "snap", quiet = true, encode = encodeRec, decode = decodeRec })
end
function Recipes.HasRecipes(id) return hasRecipes[id] == true end

local function save(db, ds, key, rec, now)
  local old = Snap.Get(db, ds, key)
  if old and Store.Encode(Store.datasets[ds], old) == Store.Encode(Store.datasets[ds], rec) then return false end
  Snap.Put(db, ds, key, rec, now)
  if ns.Comm then ns.Comm.Push(Snap.Line(ds, key, rec)) end
  return true
end

-- ---------------------------------------------------------------- läsa ur spelet: yrkena
local function plain(v)
  if issecretvalue and issecretvalue(v) then return nil end
  return v
end

-- Yrkena den inloggade har: { { id, name, rank, max }, ... }, eller nil när svaret inte går att lita på.
-- GetProfessions ger fem platser (två primära, First Aid, Fishing, Cooking), där vilken som helst kan vara nil.
function Recipes.ReadProfessions()
  if type(GetProfessions) ~= "function" or type(GetProfessionInfo) ~= "function" then return nil end
  local res = { pcall(GetProfessions) }
  if not res[1] then return nil end
  local list = {}
  for i = 2, 6 do
    if res[i] then
      local r = { pcall(GetProfessionInfo, res[i]) }   -- namn, ikon, nivå, högsta nivå, -, -, skillLine
      local id, name = r[1] and tonumber(plain(r[8])), plain(r[2])
      if not id or type(name) ~= "string" then return nil end
      list[#list + 1] = { id = id, name = name, rank = tonumber(plain(r[4])) or 0, max = tonumber(plain(r[5])) or 0 }
    end
  end
  return list
end

local gone     -- yrkena som saknades vid förra läsningen: tas bort först när två läsningar säger samma sak
function Recipes.ScanProfessions()
  local db, list = ns.db, Recipes.ReadProfessions()
  if not db or not list then return false end
  local key, have, missing = ns.PlayerKey(), {}, {}
  if #list == 0 and Snap.Get(db, "prof", key) then return false end   -- inga yrken alls: tros bara när inget annat är känt
  for _, p in ipairs(list) do have[p.id] = true end
  local old = Snap.Get(db, "prof", key)
  for _, p in ipairs(old and old.list or {}) do if not have[p.id] then missing[#missing + 1] = p.id end end
  local text = table.concat(missing, ",")
  if text ~= "" and text ~= gone then
    gone = text
    ns.Debounce("ProfAgain", Recipes.CONFIRM, Recipes.ScanProfessions)
    return false
  end
  gone = nil
  if not save(db, "prof", key, { list = list }, ns.Now()) then return false end
  ns:Fire("DataChanged")
  return true
end

-- ---------------------------------------------------------------- läsa ur spelet: recepten i det öppna fönstret
-- false för länkade yrken, gillets recept och det en NPC tillverkar.
local function own(T)
  for _, name in ipairs({ "IsTradeSkillLinked", "IsTradeSkillGuild", "IsTradeSkillGuildMember", "IsNPCCrafting" }) do
    if T[name] then
      local ok, v = pcall(T[name])
      if ok and v then return false end
    end
  end
  return true
end

-- Receptet i vår form. Valfria material hoppas över.
local function recipe(id, s)
  local r = { id = id, mats = {} }
  if type(s) ~= "table" then return r end
  local out = tonumber(s.outputItemID)
  if out and out > 0 then r.out, r.qty = out, math.max(1, tonumber(s.quantityMin) or 1) end
  local basic = Enum and Enum.CraftingReagentType and Enum.CraftingReagentType.Basic
  for _, slot in ipairs(s.reagentSlotSchematics or {}) do
    local mat, n = slot.reagents and slot.reagents[1], tonumber(slot.quantityRequired) or 0
    if (basic == nil or slot.reagentType == nil or slot.reagentType == basic) and mat and mat.itemID and n > 0 then
      r.mats[#r.mats + 1] = mat.itemID
      r.mats[#r.mats + 1] = n
    end
  end
  return r
end

-- Sparar recepten i det öppna yrket. Returnerar yrkets id och antalet recept, eller nil.
local fewer = {}      -- [yrke] = antal: listan var kortare än den sparade; sparas när nästa läsning säger samma sak
function Recipes.Capture()
  local T, db = C_TradeSkillUI, ns.db
  if not (db and T and T.GetBaseProfessionInfo and T.GetAllRecipeIDs and T.GetRecipeInfo and T.GetRecipeSchematic) or not own(T) then return nil end
  local ok, info = pcall(T.GetBaseProfessionInfo)
  local prof = ok and type(info) == "table" and tonumber(info.professionID)
  if not prof or not hasRecipes[prof] then return nil end
  local okIds, ids = pcall(T.GetAllRecipeIDs)
  local list = {}
  for _, id in ipairs(okIds and type(ids) == "table" and ids or {}) do
    local okR, r = pcall(T.GetRecipeInfo, id)
    if okR and type(r) == "table" and r.learned then
      local okS, s = pcall(T.GetRecipeSchematic, id, false)
      list[#list + 1] = recipe(id, okS and s or nil)
    end
  end
  if #list == 0 then return nil end   -- tom innan spelet har laddat den
  table.sort(list, function(a, b) return a.id < b.id end)
  local key = ns.PlayerKey()
  local old = Snap.Get(db, "rec_" .. prof, key)
  if old and #list < #old.list and fewer[prof] ~= #list then
    fewer[prof] = #list
    ns.Debounce("RecipesAgain", Recipes.CONFIRM, Recipes.Capture)
    return nil
  end
  fewer[prof] = nil
  if save(db, "rec_" .. prof, key, { list = list }, ns.Now()) then ns:Fire("DataChanged") end
  return prof, #list
end

-- Recepten som addonet Profession Export redan har läst på det här kontot, för de yrken som inte är lästa här.
-- Returnerar antalet yrken som hämtades.
function Recipes.Import(db)
  local src = rawget(_G, "ProfessionExportDB")
  local n = 0
  for name, ch in pairs(type(src) == "table" and type(src.chars) == "table" and src.chars or {}) do
    local char = Snap.Get(db, "char", name)
    if char and char.account == db.account.id and type(ch) == "table" then
      for id, p in pairs(type(ch.profs) == "table" and ch.profs or {}) do
        if hasRecipes[id] and type(p) == "table" and type(p.recipes) == "table" and tonumber(p.at) and not Snap.Get(db, "rec_" .. id, name) then
          local list = {}
          for _, r in ipairs(p.recipes) do
            if tonumber(r.id) then list[#list + 1] = { id = r.id, out = r.o, qty = r.o and r.q or nil, mats = r.r or {} } end
          end
          table.sort(list, function(a, b) return a.id < b.id end)
          if #list > 0 and Snap.Merge(db, "rec_" .. id, name, { list = list, t = math.floor(p.at) }) then n = n + 1 end
          -- yrket självt, tills karaktären har loggat in
          local rec = Snap.Get(db, "prof", name)
          if not rec and Snap.Merge(db, "prof", name, { list = {}, t = math.floor(p.at), imported = true }) then rec = Snap.Get(db, "prof", name) end
          if rec and rec.imported then
            rec.t = math.max(rec.t, math.floor(p.at))
            rec.list[#rec.list + 1] = { id = id, name = tostring(p.name), rank = tonumber(p.skill) or 0, max = tonumber(p.max) or 0 }
          end
        end
      end
    end
  end
  return n
end

-- ---------------------------------------------------------------- frågor
-- Karaktärens yrken, primära först: { { id, name, rank, max, recipes = antal, eller nil om de inte är lästa }, ... }.
function Recipes.Of(db, key)
  local out = {}
  local rec = Snap.Get(db, "prof", key)
  for _, p in ipairs(rec and rec.list or {}) do
    local r = hasRecipes[p.id] and Snap.Get(db, "rec_" .. p.id, key)
    out[#out + 1] = { id = p.id, name = p.name, rank = p.rank, max = p.max, recipes = r and #r.list or nil }
  end
  table.sort(out, function(a, b)
    if (SECONDARY[a.id] or false) ~= (SECONDARY[b.id] or false) then return not SECONDARY[a.id] end
    return a.name < b.name
  end)
  return out
end

-- Receptets namn är spellens; annars föremålets.
function Recipes.Name(r)
  if C_Spell and C_Spell.GetSpellName then
    local ok, n = pcall(C_Spell.GetSpellName, r.id)
    if ok and type(n) == "string" and n ~= "" then return n end
  end
  return r.out and ns.Ledger.ItemName(r.out) or ("spell " .. r.id)
end

-- Är något yrkes recept lästa på någon karaktär? any = finns det något yrke att läsa.
function Recipes.AnyRead(db)
  for name, set in pairs(db.snap) do
    if type(name) == "string" and name:find("^rec_") and type(set) == "table" and next(set) then return true, true end
  end
  for _, rec in pairs(ns.Snap.All(db, "prof")) do if rec.list and #rec.list > 0 then return false, true end end
  return false, false
end

-- Allt som någon kan, från synliga och dolda karaktärer. Byggs vid behov och glöms när något ändras.
--   list  = { { id, prof = yrke, out, qty, mats, who = { { key, rank }, ... } högst nivå först }, ... }
--   byOut = [föremål] = { recept, ... }     profs = { { id, name }, ... } på namn
--   chars = [yrke] = { { key, rank, read = recepten är lästa }, ... }
--   unread = { { key, name = yrket }, ... }
local index
function Recipes.Clear() index = nil end
function Recipes.Index(db)
  if index then return index end
  local ix = { list = {}, byOut = {}, profs = {}, chars = {}, unread = {} }
  local byId, seen = {}, {}
  for _, e in ipairs(Store.Chars(db)) do
    for _, p in ipairs(Recipes.Of(db, e.key)) do
      if hasRecipes[p.id] then
        if not seen[p.id] then seen[p.id] = true; ix.profs[#ix.profs + 1] = { id = p.id, name = p.name } end
        ix.chars[p.id] = ix.chars[p.id] or {}
        table.insert(ix.chars[p.id], { key = e.key, rank = p.rank, read = p.recipes ~= nil })
        if not p.recipes then ix.unread[#ix.unread + 1] = { key = e.key, name = p.name } end
        for _, r in ipairs(p.recipes and Snap.Get(db, "rec_" .. p.id, e.key).list or {}) do
          local x = byId[r.id]
          if not x then
            x = { id = r.id, prof = p.id, profName = p.name, out = r.out, qty = r.qty, mats = r.mats or {}, who = {} }
            byId[r.id] = x
            ix.list[#ix.list + 1] = x
            if r.out then ix.byOut[r.out] = ix.byOut[r.out] or {}; table.insert(ix.byOut[r.out], x) end
          end
          x.who[#x.who + 1] = { key = e.key, rank = p.rank }
        end
      end
    end
  end
  local function byRank(a, b) if a.rank ~= b.rank then return a.rank > b.rank end return a.key < b.key end
  for _, x in ipairs(ix.list) do table.sort(x.who, byRank) end
  for _, c in pairs(ix.chars) do table.sort(c, byRank) end
  table.sort(ix.profs, function(a, b) return a.name < b.name end)
  table.sort(ix.unread, function(a, b) if a.key ~= b.key then return a.key < b.key end return a.name < b.name end)
  index = ix
  return ix
end

-- Kostnad, intäkt efter AH:s andel och vinst till dagens priser (samma priser som Cooldowns). Det som inte har något
-- pris ger nil. En förtrollning har ingen intäkt. price = funktion som ger pris och källa.
function Recipes.Value(x, price)
  local cost = 0
  for i = 1, #x.mats - 1, 2 do
    local p = price(x.mats[i])
    if not p then cost = nil break end
    cost = cost + p * x.mats[i + 1]
  end
  if #x.mats == 0 then cost = nil end
  local sell
  if x.out then
    local p, source = price(x.out)
    if p and source == "ah" then sell = math.floor(p * (x.qty or 1) * ns.CD.Prices.Cut()) end
  end
  return cost, sell, cost and sell and sell - cost or nil
end

-- Raderna på sidan. filter = { prof, char, search, have = bara det som materialen räcker till }.
-- can = hur många gånger materialen räcker, från alla karaktärer (nil utan material).
function Recipes.Rows(db, filter)
  local cache, stock, out = {}, {}, {}
  local function price(item)
    local c = cache[item]
    if not c then
      local p, _, source = ns.CD.Prices.Item(item)
      c = { p, source }
      cache[item] = c
    end
    return c[1], c[2]
  end
  for _, loc in ipairs(ns.Inventory.LOCS) do
    if loc ~= "ah" then
      for _, rec in pairs(Snap.All(db, "inv_" .. loc)) do
        for id, it in pairs(rec.items or {}) do stock[id] = (stock[id] or 0) + (it.n or 0) end
      end
    end
  end
  local search = filter.search and filter.search ~= "" and filter.search:lower() or nil
  for _, x in ipairs(Recipes.Index(db).list) do
    local keep = not filter.prof or filter.prof == "all" or filter.prof == x.prof
    if keep and filter.char and filter.char ~= "all" then
      keep = false
      for _, w in ipairs(x.who) do if w.key == filter.char then keep = true end end
    end
    if keep then
      local r = { id = x.id, prof = x.prof, profName = x.profName, out = x.out, qty = x.qty, mats = x.mats, who = x.who, name = Recipes.Name(x), stock = stock }
      if search and not r.name:lower():find(search, 1, true)
        and not (x.out and ns.Ledger.ItemName(x.out):lower():find(search, 1, true)) then keep = false end
      if keep then
        for i = 1, #x.mats - 1, 2 do
          local n = math.floor((stock[x.mats[i]] or 0) / x.mats[i + 1])
          r.can = math.min(r.can or n, n)
        end
        if not filter.have or (r.can or 0) > 0 then
          r.cost, r.sell, r.profit = Recipes.Value(x, price)
          out[#out + 1] = r
        end
      end
    end
  end
  return out
end

-- ---------------------------------------------------------------- receptföremål ("Pattern: Mooncloth Bag")
-- Föremålets underklass (Enum.ItemRecipeSubclass) -> yrke
local SUBCLASS = { [1] = 165, [2] = 197, [3] = 202, [4] = 164, [5] = 185, [6] = 171, [7] = 129, [8] = 333 }
local function simple(s) return (s:lower():gsub("[%s%p]", "")) end

-- Är föremålet ett recept: yrkets id, vilka som kan det och vilka som har yrket men inte kan det (bara de som är lästa).
-- Matchas på namnet efter kolonet. nil för allt annat.
function Recipes.Teaches(db, item)
  if not (C_Item and C_Item.GetItemInfoInstant) then return nil end
  local r = { pcall(C_Item.GetItemInfoInstant, item) }
  local prof = r[1] and r[7] == 9 and SUBCLASS[r[8] or 0]
  if not prof then return nil end
  local full = ns.Ledger.ItemName(item)
  local want = full:match(":%s*(.+)$")
  if not want or full:find("^item:") then return nil end
  want = simple(want)
  local ix, knows, known, lacks = Recipes.Index(db), {}, {}, {}
  for _, x in ipairs(ix.list) do
    if x.prof == prof and (simple(Recipes.Name(x)) == want or (x.out and simple(ns.Ledger.ItemName(x.out)) == want)) then
      for _, w in ipairs(x.who) do if not knows[w.key] then knows[w.key] = true; known[#known + 1] = w end end
    end
  end
  for _, c in ipairs(ix.chars[prof] or {}) do if c.read and not knows[c.key] then lacks[#lacks + 1] = c end end
  return prof, known, lacks
end

-- ---------------------------------------------------------------- händelser
local f = CreateFrame("Frame")
Recipes.failedEvents = W.RegisterEvents(f, { "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "NEW_RECIPE_LEARNED", "SKILL_LINES_CHANGED" })
f:SetScript("OnEvent", function(_, event)
  if not ns.db then return end
  if event ~= "SKILL_LINES_CHANGED" then ns.Debounce("Recipes", 1, Recipes.Capture) end
  if event ~= "TRADE_SKILL_LIST_UPDATE" then ns.Debounce("Professions", 20, Recipes.ScanProfessions) end   -- väntar in en skur av skill-ups
end)
ns:On("Login", function()
  if Recipes.Import(ns.db) > 0 then ns:Fire("DataChanged") end
  if C_Timer and C_Timer.After then C_Timer.After(6, Recipes.ScanProfessions) end
end)
ns:On("Reset", Recipes.ScanProfessions)
ns:On("DataChanged", Recipes.Clear)
