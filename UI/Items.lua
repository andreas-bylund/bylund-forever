local ADDON, ns = ...
-- Fliken "Items": vad du har på alla konton och vad det är värt (Inventory.lua, Prices.lua).
--   Överst: konto, plats (väskor, bank, post, AH), sökruta. Raden under: värde och antal föremål.
--   Lista: Item (ikon, namn i kvalitetens färg), Who has it, Total, Bags, Bank, Mail, AH, Each, Value. Sorterad på värde.
--   Hover visar föremålet och alla som har det.
-- Valen sparas i db.itemsUI.
local W, L = ns.W, ns.L
local UI_Items = {}
ns.UI_Items = UI_Items

local function money(v) return W.FormatMoney(v, true) end

local COLS = {
  { key = "item", label = L.IT_ITEM, w = 0 },
  { key = "who", label = L.IT_WHO, w = 170 },
  { key = "total", label = L.IT_TOTAL, w = 60, align = "RIGHT", defaultDesc = true },
  { key = "bags", label = L.IT_BAGS, w = 54, align = "RIGHT", defaultDesc = true },
  { key = "bank", label = L.IT_BANK, w = 54, align = "RIGHT", defaultDesc = true },
  { key = "mail", label = L.IT_MAIL, w = 48, align = "RIGHT", defaultDesc = true },
  { key = "ah", label = L.IT_AH, w = 44, align = "RIGHT", defaultDesc = true },
  { key = "unit", label = L.IT_EACH, w = 80, align = "RIGHT", defaultDesc = true },
  { key = "value", label = L.IT_VALUE, w = 84, align = "RIGHT", defaultDesc = true },
}

-- Namnet i kvalitetens färg (vitt tills spelet har läst in föremålet).
local function qualityColor(id)
  if not (C_Item and C_Item.GetItemQualityByID) then return nil end
  local ok, q = pcall(C_Item.GetItemQualityByID, id)
  local c = ok and q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
  return c and c.hex or nil
end

-- Namnet i kvalitetens färg; refresh körs när spelet har läst in ett namn som saknades.
function UI_Items.Name(id, refresh)
  local color, name = qualityColor(id), ns.Ledger.ItemName(id, refresh)
  return color and (color .. name .. "|r") or name
end

UI_Items.QualityColor = qualityColor

-- En rad med ikon framför namnet: UI_Items.AddIcon i W.Tables onRow, UI_Items.PlaceIcon i fillRow (texten i cellen
-- flyttas åt höger; x och w är kolumnens).
function UI_Items.AddIcon(row)
  row.icon = row:CreateTexture(nil, "ARTWORK")
  row.icon:SetSize(20, 20)
  row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
end
function UI_Items.PlaceIcon(row, cell, x, w, texture)
  row.icon:ClearAllPoints(); row.icon:SetPoint("LEFT", row, "LEFT", x + 5, 0)
  row.icon:SetTexture(texture)
  cell:ClearAllPoints(); cell:SetPoint("LEFT", row, "LEFT", x + 32, 0); cell:SetWidth(w - 34)
end

-- Vilka som har föremålet, den med flest först: { { key, n }, ... }.
function UI_Items.Holders(r)
  if not r.held then
    r.held = {}
    for key, n in pairs(r.holders) do r.held[#r.held + 1] = { key = key, n = n } end
    table.sort(r.held, function(a, b) if a.n ~= b.n then return a.n > b.n end return a.key < b.key end)
  end
  return r.held
end

local function charName(key)
  local ch = ns.Snap.Get(ns.db, "char", key)
  return ns.UI_Characters.ClassColor(ch and ch.class) .. key .. "|r"
end

function UI_Items.Model(db)
  local o = db.itemsUI
  local scope = o.account ~= "all" and { account = o.account } or nil
  local rows = ns.Inventory.Rows(db, { scope = scope, loc = o.loc, search = o.search, worn = true,
    nameOf = function(id) return ns.Ledger.ItemName(id) end })
  local value = 0
  for _, r in ipairs(rows) do value = value + r.value end
  return { rows = rows, value = value }
end

-- Konton som har någon karaktär med inventering.
function UI_Items.Accounts(db)
  local seen, out = {}, {}
  for _, loc in ipairs(ns.Inventory.LOCS) do
    for key in pairs(ns.Snap.All(db, "inv_" .. loc)) do
      local ch = ns.Snap.Get(db, "char", key)
      local id = ch and ch.account
      if id and id ~= "" and not seen[id] then
        seen[id] = true
        out[#out + 1] = { id = id, label = ns.AccountLabel(id) }
      end
    end
  end
  table.sort(out, function(a, b) return a.label:lower() < b.label:lower() end)
  return out
end

function UI_Items.Build(page)
  local db = ns.db
  local api = {}
  local o = db.itemsUI
  local function changed() api.Refresh() end

  local account = W.Select(page, 160, { { value = "all", label = L.OV_ALL_ACCOUNTS } }, o.account, function(v) db.itemsUI.account = v; changed() end)
  account:SetPoint("TOPLEFT", 0, 0)
  local locs = { { value = "all", label = L.IT_LOC_all } }
  for _, loc in ipairs(ns.Inventory.LOCS) do locs[#locs + 1] = { value = loc, label = L["IT_LOC_" .. loc] } end
  locs[#locs + 1] = { value = "worn", label = L.IT_LOC_worn }
  local loc = W.Select(page, 130, locs, o.loc, function(v) db.itemsUI.loc = v; changed() end)
  loc:SetPoint("LEFT", account, "RIGHT", 8, 0)
  local search = W.TextBox(page, 180, L.IT_SEARCH, function(text)
    db.itemsUI.search = text ~= "" and text or nil
    ns.Debounce("ItemsSearch", 0.3, changed)
  end, 40)
  search:SetPoint("LEFT", loc, "RIGHT", 8, 0)

  local summary = W.Label(page, "", "GameFontHighlight", "text")
  summary:SetPoint("TOPLEFT", account, "BOTTOMLEFT", 4, -8)
  summary:SetPoint("RIGHT", page, "RIGHT", -4, 0)
  summary:SetJustifyH("LEFT")
  summary:SetWordWrap(false)

  local function name(id) return ns.Ledger.ItemName(id, function() ns.Debounce("ItemsNames", 0.5, changed) end) end

  -- prisgrafen för ett föremål (klick på en rad); dold tills något är valt
  local selected
  local head = CreateFrame("Frame", nil, page)
  head:SetPoint("TOPLEFT", summary, "BOTTOMLEFT", -4, -8)
  head:SetPoint("RIGHT", page, "RIGHT", 0, 0)
  head:SetHeight(22)
  local close = W.GoldButton(head, L.IT_CHART_CLOSE, 70, 22, function() selected = nil; changed() end)
  close:SetPoint("RIGHT", 0, 0)
  local periods = {}
  for _, p in ipairs(ns.ItemHistory.PERIODS) do periods[#periods + 1] = { value = p.key, label = L["OV_PERIOD_" .. p.key] } end
  local period = W.Select(head, 100, periods, o.period or "30d", function(v) db.itemsUI.period = v; changed() end)
  period:SetPoint("RIGHT", close, "LEFT", -8, 0)
  local chartTitle = W.Label(head, "", "GameFontHighlight", "text")
  chartTitle:SetPoint("LEFT", 4, 0)
  chartTitle:SetPoint("RIGHT", period, "LEFT", -8, 0)
  chartTitle:SetJustifyH("LEFT")
  chartTitle:SetWordWrap(false)
  local chart = W.Chart(page, { trim = true, formatValue = money, emptyText = L.IT_CHART_EMPTY })
  chart:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -4)
  chart:SetPoint("RIGHT", page, "RIGHT", 0, 0)
  chart:SetHeight(140)

  local list = W.Table(page, COLS, { sort = db.itemsUI.sort, noTitle = true, rowH = 28, headH = 22, font = "GameFontHighlight", rowTip = L.IT_ROW_TIP,
    onClick = function(r, button)
      if button == "RightButton" then return end
      if selected == r.item then selected = nil else selected = r.item end
      changed()
    end,
    tooltipFn = function(r, tt)
      ns.ItemTip.off = true    -- listan nedan är redan här: inte två gånger
      if tt.SetItemByID then pcall(tt.SetItemByID, tt, r.item) end
      ns.ItemTip.off = nil
      local holders = UI_Items.Holders(r)
      tt:AddLine(" ")
      for i = 1, math.min(8, #holders) do tt:AddDoubleLine(charName(holders[i].key), tostring(holders[i].n), 0.8, 0.8, 0.8, 1, 1, 1) end
      if #holders > 8 then tt:AddLine(L.IT_MORE:format(#holders - 8), 0.6, 0.6, 0.6) end
      if r.by.worn then tt:AddLine(L.IT_WORN_TIP:format(r.by.worn), 0.6, 0.6, 0.6, true) end
      if r.bound > 0 then tt:AddLine(L.IT_BOUND_TIP:format(r.bound), 0.6, 0.6, 0.6, true) end
      if r.source == "vendor" then tt:AddLine(L.IT_VENDOR_TIP, 0.6, 0.6, 0.6, true) end
    end,
    onRow = UI_Items.AddIcon,
    fillRow = function(row, r, x, w) UI_Items.PlaceIcon(row, row.cells[1], x, w, W.ItemIcon(r.item)) end })
  local function layoutList(withChart)
    list:ClearAllPoints()
    if withChart then list:SetPoint("TOPLEFT", chart, "BOTTOMLEFT", 0, -8)
    else list:SetPoint("TOPLEFT", summary, "BOTTOMLEFT", -4, -8) end
    list:SetPoint("BOTTOMRIGHT", 0, 0)
  end
  layoutList(false)

  local function cell(r, key)
    if key == "item" then return UI_Items.Name(r.item, function() ns.Debounce("ItemsNames", 0.5, changed) end)
    elseif key == "who" then
      local held = UI_Items.Holders(r)
      if not held[1] then return "" end
      return charName(held[1].key) .. (#held > 1 and W.Colored("dim", "  +" .. (#held - 1)) or "")
    elseif key == "total" then return tostring(r.total)
    elseif key == "unit" then
      if not r.unit then return W.Colored("dim", "-") end
      return r.source == "vendor" and W.Colored("muted", money(r.unit)) or money(r.unit)
    elseif key == "value" then return r.value > 0 and money(r.value) or W.Colored("dim", "-") end
    local n = r.by[key]
    return n and tostring(n) or ""
  end
  local function value(r, key)
    if key == "item" then return name(r.item):lower()
    elseif key == "who" then return UI_Items.Holders(r)[1] and UI_Items.Holders(r)[1].key:lower() or nil
    elseif key == "total" or key == "value" then return r[key]
    elseif key == "unit" then return r.unit or 0 end
    return r.by[key] or 0
  end

  function api.Refresh()
    db = ns.db
    o = db.itemsUI
    local known = o.account == "all"
    account.options = { { value = "all", label = L.OV_ALL_ACCOUNTS } }
    for _, a in ipairs(UI_Items.Accounts(db)) do
      account.options[#account.options + 1] = { value = a.id, label = a.label }
      if a.id == o.account then known = true end
    end
    if not known then o.account = "all" end
    account:SetValue(o.account); loc:SetValue(o.loc)
    if search:GetText() ~= (o.search or "") and not search:HasFocus() then search:SetValue(o.search or "") end
    local m = UI_Items.Model(db)
    api.model = m
    local text = L.IT_SUMMARY:format(W.FormatMoney(m.value), ns.Plural(#m.rows, L.IT_ONE, L.IT_MANY))
    if not ns.Prices.HasAuctionator() then text = text .. "   |   " .. W.Colored("warn", L.IT_NO_AUCTIONATOR) end
    summary:SetText(text)
    list:Render(m.rows, nil, cell, value, L.IT_EMPTY)
    -- prisgrafen
    api.selected = selected
    head:SetShown(selected ~= nil); chart:SetShown(selected ~= nil)
    layoutList(selected ~= nil)
    if selected then
      o.period = o.period or "30d"
      local now = ns.Now()
      local from = ns.ItemHistory.PeriodStart(db, o.period, now)
      local points = ns.ItemHistory.PriceSeries(db, selected, from, now)
      api.points = points
      local last = points[#points]
      chartTitle:SetText(L.IT_CHART_TITLE:format(name(selected))
        .. (last and ("   " .. W.Colored("dim", L.IT_CHART_NOW:format(money(last[2])))) or ""))
      chart:SetData({ { label = L.IT_EACH, color = "title", points = points } }, from, now)
      period:SetValue(o.period)
    end
  end
  api.OnShow = api.Refresh
  api.list, api.summary, api.account, api.loc, api.search = list, summary, account, loc, search
  api.chart, api.chartTitle, api.period = chart, chartTitle, period
  function api.Select(id) selected = id; api.Refresh() end
  api.Refresh()
  return api
end
