local ADDON, ns = ...
-- Sidan "Crafting: Recipes": allt någon av karaktärerna kan tillverka (Recipes.lua) och vem som gör det.
--   Överst: yrke, karaktär, sökruta, "I have the materials". Raden under: antalet recept och vilka yrken som inte är lästa.
--   Lista: Recipe, Profession, Who can make it, Materials, Sells for, Profit. Sorterad på namn.
--   Hover visar föremålet, materialen (så många du har av varje) och alla som kan receptet.
--   Klick öppnar karaktärens sida; kan flera det väljer man i en meny.
-- Valen sparas i db.recipesUI.
local W, L = ns.W, ns.L
local UI_Recipes = {}
ns.UI_Recipes = UI_Recipes

local function money(v) return W.FormatMoney(v, true) end
local function signed(v) return (v < 0 and "-" or "") .. money(math.abs(v)) end

local COLS = {
  { key = "name", label = L.RC_RECIPE, w = 0 },
  { key = "prof", label = L.RC_PROF, w = 104 },
  { key = "who", label = L.RC_WHO, w = 170 },
  { key = "cost", label = L.RC_COST, w = 84, align = "RIGHT", defaultDesc = true, tip = L.RC_COST_TIP },
  { key = "sell", label = L.RC_SELL, w = 84, align = "RIGHT", defaultDesc = true, tip = L.RC_SELL_TIP },
  { key = "profit", label = L.RC_PROFIT, w = 84, align = "RIGHT", defaultDesc = true },
}

local function charName(key)
  local ch = ns.Snap.Get(ns.db, "char", key)
  return ns.UI_Characters.ClassColor(ch and ch.class) .. key .. "|r"
end
UI_Recipes.CharName = charName

-- Öppnar sidan med ett visst yrke och en viss karaktär.
function UI_Recipes.Open(char, prof)
  local o = ns.db.recipesUI
  o.char, o.prof, o.search, o.have = char or "all", prof or "all", nil, false
  ns.UI:ShowTab("recipes")
end

function UI_Recipes.Build(page)
  local api, db = {}, ns.db
  local o = db.recipesUI
  local function changed() api.Refresh() end
  local function later() ns.Debounce("RecipeNames", 0.5, changed) end

  local prof = W.Select(page, 160, {}, nil, function(v) db.recipesUI.prof = v; changed() end)
  prof:SetPoint("TOPLEFT", 0, 0)
  local char = W.Select(page, 170, {}, nil, function(v) db.recipesUI.char = v; changed() end)
  char:SetPoint("LEFT", prof, "RIGHT", 8, 0)
  local search = W.TextBox(page, 170, L.RC_SEARCH, function(text)
    db.recipesUI.search = text ~= "" and text or nil
    ns.Debounce("RecipesSearch", 0.3, changed)
  end, 40)
  search:SetPoint("LEFT", char, "RIGHT", 8, 0)
  local have = W.Checkbox(page, L.RC_HAVE, o.have, function(v) db.recipesUI.have = v; changed() end, L.RC_HAVE_TIP)
  have:SetPoint("LEFT", search, "RIGHT", 10, 0)

  local summary = W.Label(page, "", "GameFontHighlight", "text")
  summary:SetPoint("TOPLEFT", prof, "BOTTOMLEFT", 4, -8)
  summary:SetPoint("RIGHT", page, "RIGHT", -4, 0)
  summary:SetJustifyH("LEFT")
  summary:SetWordWrap(false)

  local list = W.Table(page, COLS, { sort = o.sort, noTitle = true, rowH = 28, headH = 22, font = "GameFontHighlight", rowTip = L.RC_ROW_TIP,
    onRow = ns.UI_Items.AddIcon,
    fillRow = function(row, r, x, w)
      ns.UI_Items.PlaceIcon(row, row.cells[1], x, w, r.out and W.ItemIcon(r.out) or ns.Recipes.ICONS[r.prof])
    end,
    onClick = function(r, _, row)
      if #r.who == 1 then ns.UI_Character.Open(r.who[1].key) return end
      local items = { { text = L.RC_WHO, header = true } }
      for _, w in ipairs(r.who) do
        items[#items + 1] = { text = charName(w.key) .. W.Colored("dim", "  " .. w.rank), onClick = function() ns.UI_Character.Open(w.key) end }
      end
      W.ShowPopup(row, items, 220)
    end,
    tooltipFn = function(r, tt)
      if r.out and tt.SetItemByID then
        ns.ItemTip.off = true    -- vilka som kan det står redan nedan
        pcall(tt.SetItemByID, tt, r.out)
        ns.ItemTip.off = nil
      else tt:AddLine(r.name, 1, 0.82, 0.25) end
      if #r.mats > 0 then
        tt:AddLine(" ")
        tt:AddLine(L.RC_COST, 1, 0.82, 0.25)
        for i = 1, #r.mats - 1, 2 do
          local n, need = r.stock[r.mats[i]] or 0, r.mats[i + 1]
          tt:AddDoubleLine(need .. " " .. ns.UI_Items.Name(r.mats[i], later), W.Colored(n >= need and "good" or "dim", L.RC_YOU_HAVE:format(n)), 1, 1, 1, 1, 1, 1)
        end
      end
      if (r.can or 0) > 0 then tt:AddLine(L.RC_ENOUGH:format(r.can), 0.6, 0.6, 0.6) end
      tt:AddLine(" ")
      tt:AddLine(L.RC_WHO, 1, 0.82, 0.25)
      for i = 1, math.min(8, #r.who) do tt:AddDoubleLine(charName(r.who[i].key), r.profName .. " " .. r.who[i].rank, 1, 1, 1, 0.8, 0.8, 0.8) end
      if #r.who > 8 then tt:AddLine(L.IT_MORE:format(#r.who - 8), 0.6, 0.6, 0.6) end
    end })
  list:SetPoint("TOPLEFT", summary, "BOTTOMLEFT", -4, -8)
  list:SetPoint("BOTTOMRIGHT", 0, 0)

  local dash = W.Colored("dim", "-")
  local function cell(r, key)
    if key == "name" then
      if r.out then ns.Ledger.ItemName(r.out, later) end   -- läser in färgen
      local color = r.out and ns.UI_Items.QualityColor(r.out)
      local name = color and (color .. r.name .. "|r") or r.name
      return name .. ((r.qty or 1) > 1 and W.Colored("dim", "  x" .. r.qty) or "")
    elseif key == "prof" then return W.Colored("muted", r.profName)
    elseif key == "who" then return charName(r.who[1].key) .. (#r.who > 1 and W.Colored("dim", "  +" .. (#r.who - 1)) or "")
    elseif key == "profit" then return r.profit and W.Colored(r.profit >= 0 and "good" or "bad", signed(r.profit)) or dash end
    return r[key] and money(r[key]) or dash
  end
  local function value(r, key)
    if key == "name" then return r.name:lower() elseif key == "prof" then return r.profName elseif key == "who" then return r.who[1].key end
    return r[key] or -math.huge
  end

  function api.Refresh()
    db = ns.db
    o = db.recipesUI
    local ix = ns.Recipes.Index(db)
    prof.options = { { value = "all", label = L.RC_ALL_PROFS } }
    char.options = { { value = "all", label = L.RC_ALL_CHARS } }
    local okProf, okChar, seen = o.prof == "all", o.char == "all", {}
    for _, p in ipairs(ix.profs) do
      prof.options[#prof.options + 1] = { value = p.id, label = p.name }
      if p.id == o.prof then okProf = true end
      for _, c in ipairs(ix.chars[p.id]) do seen[c.key] = seen[c.key] or c.read end
    end
    for _, e in ipairs(ns.Store.Chars(db)) do
      if seen[e.key] then
        char.options[#char.options + 1] = { value = e.key, label = charName(e.key) }
        if e.key == o.char then okChar = true end
      end
    end
    if not okProf then o.prof = "all" end
    if not okChar then o.char = "all" end
    prof:SetValue(o.prof); char:SetValue(o.char); have:SetValue(o.have)
    if search:GetText() ~= (o.search or "") and not search:HasFocus() then search:SetValue(o.search or "") end
    local rows = ns.Recipes.Rows(db, o)
    api.rows = rows
    local text = ns.Plural(#rows, L.RC_ONE, L.RC_MANY)
    if #ix.unread > 0 then
      local parts = {}
      for i, u in ipairs(ix.unread) do   -- "Bylund Rogue (Cooking, Mining)"; karaktärerna kommer i ordning
        if i > 1 and ix.unread[i - 1].key == u.key then parts[#parts][2] = parts[#parts][2] .. ", " .. u.name
        else parts[#parts + 1] = { u.key, u.name } end
      end
      local more = #parts - 2
      for i, c in ipairs(parts) do parts[i] = i <= 2 and (c[1] .. " (" .. c[2] .. ")") or nil end
      if more > 0 then parts[3] = "+" .. more end
      text = text .. "   |   " .. W.Colored("warn", L.RC_UNREAD:format(table.concat(parts, ", ")))
    end
    if not ns.Prices.HasAuctionator() then text = text .. "   |   " .. W.Colored("warn", L.RC_NO_AUCTIONATOR) end
    summary:SetText(text)
    list:Render(rows, nil, cell, value, #ix.list == 0 and L.RC_EMPTY or L.RC_NO_MATCH)
  end
  api.OnShow = api.Refresh
  api.list, api.summary, api.prof, api.char, api.search, api.have = list, summary, prof, char, search, have
  api.Refresh()
  return api
end
