local ADDON, ns = ...
-- Sidan "Items: What you gathered": vad disenchanting, gathering, pickpocketing och tjänster har gett (History.lua).
--   Överst: vad (Everything, Disenchanting ...), konto, period, sökruta. Raden under: vyerna, och till höger antal och värde.
--   By item:    Item, Who got it, Times, Amount, Each, Value. Hover visar föremålet och var det kom ifrån.
--   By source:  From, What it gave, Times, Average, Value. Samma urval summerat per källa.
--   Every time: When, Got, From, Character, Value.
-- Klick på en rad i de två första söker på den under "Every time". Valen sparas i db.historyUI.
local W, L, Snap = ns.W, ns.L, ns.Snap
local UI_History = {}
ns.UI_History = UI_History
UI_History.VIEWS = { "items", "sources", "times" }

local function money(v) return W.FormatMoney(v, true) end

local ITEMS = {
  { key = "item", label = L.HI_ITEM, w = 0 },
  { key = "who", label = L.HI_WHO, w = 180 },
  { key = "times", label = L.HI_TIMES, w = 60, align = "RIGHT", defaultDesc = true },
  { key = "qty", label = L.HI_AMOUNT, w = 74, align = "RIGHT", defaultDesc = true },
  { key = "unit", label = L.HI_EACH, w = 90, align = "RIGHT", defaultDesc = true },
  { key = "value", label = L.HI_VALUE, w = 96, align = "RIGHT", defaultDesc = true, tip = L.HI_VALUE_TIP },
}
local GROUPS = {
  { key = "src", label = L.HI_FROM, w = 0 },
  { key = "got", label = L.HI_GOT, w = 280 },
  { key = "count", label = L.HI_TIMES, w = 60, align = "RIGHT", defaultDesc = true },
  { key = "avg", label = L.HI_AVG, w = 84, align = "RIGHT", defaultDesc = true },
  { key = "value", label = L.HI_VALUE, w = 90, align = "RIGHT", defaultDesc = true, tip = L.HI_VALUE_TIP },
}
local LIST = {
  { key = "when", label = L.HI_WHEN, w = 100, defaultDesc = true },
  { key = "got", label = L.HI_GOT, w = 0 },
  { key = "src", label = L.HI_FROM, w = 220 },
  { key = "char", label = L.HI_CHAR, w = 134 },
  { key = "value", label = L.HI_VALUE, w = 84, align = "RIGHT", defaultDesc = true, tip = L.HI_VALUE_TIP },
}

local ICON = "Interface\\Icons\\"
UI_History.ICONS = { de = "INV_Enchant_Disenchant", ga = "Trade_Mining", pp = "INV_Misc_Bag_11", sv = "INV_Misc_Coin_04" }
local COINS = "INV_Misc_Coin_01"

function UI_History.Model(db, now)
  local o = db.historyUI
  local from
  for _, p in ipairs(ns.Gold.PERIODS) do
    if p.key == o.period and p.seconds then from = now - p.seconds end
  end
  local rows = ns.History.Rows(db, { kind = o.what ~= "all" and o.what or nil,
    scope = o.account ~= "all" and { account = o.account } or nil, from = from,
    search = o.search, nameOf = function(id) return ns.Ledger.ItemName(id) end })
  return { rows = rows, totals = ns.History.Totals(rows) }
end

function UI_History.Accounts(db)
  local seen, out = {}, {}
  for _, key in ipairs(ns.Log.Keys(db, "hist")) do
    local ch = Snap.Get(db, "char", key)
    local id = ch and ch.account
    if id and id ~= "" and not seen[id] then
      seen[id] = true
      out[#out + 1] = { id = id, label = ns.AccountLabel(id) }
    end
  end
  table.sort(out, function(a, b) return a.label:lower() < b.label:lower() end)
  return out
end

-- Källan utan färg: namnet, annars "Unknown item".
local function sourceName(src, kind) return src or (kind == "de" and L.HI_UNKNOWN_de or L.HI_UNKNOWN) end

-- { { item, qty } } med det mest värda först, så att ikonen och början av texten är det som betyder något.
local function byWorth(list)
  local out = {}
  for i, l in ipairs(list) do out[i] = { item = l.item, qty = l.qty, worth = (ns.Prices.Of(l.item) or 0) * l.qty } end
  table.sort(out, function(a, b) if a.worth ~= b.worth then return a.worth > b.worth end return a.item < b.item end)
  return out
end
local function rowLoot(r) r.sorted = r.sorted or byWorth(r.loot); return r.sorted end
local function groupLoot(g)
  if not g.sorted then
    local list = {}
    for item, qty in pairs(g.loot) do list[#list + 1] = { item = item, qty = qty } end
    g.sorted = byWorth(list)
  end
  return g.sorted
end
-- Karaktärerna som fått föremålet, den med mest först.
local function holders(it)
  if not it.held then
    it.held = {}
    for key, n in pairs(it.chars) do it.held[#it.held + 1] = { key = key, n = n } end
    table.sort(it.held, function(a, b) if a.n ~= b.n then return a.n > b.n end return a.key < b.key end)
  end
  return it.held
end

function UI_History.Build(page)
  local db = ns.db
  local api = {}
  local o = db.historyUI
  local charName = ns.UI_Recipes.CharName
  local function changed() api.Refresh() end
  local function later() ns.Debounce("HistoryNames", 0.5, changed) end
  local function name(id) return ns.UI_Items.Name(id, later) end

  local kinds = { { value = "all", label = L.HI_K_all } }
  for _, k in ipairs(ns.History.KINDS) do kinds[#kinds + 1] = { value = k, label = L["HI_K_" .. k] } end
  local kind = W.Select(page, 150, kinds, o.what, function(v) db.historyUI.what = v; changed() end)
  kind:SetPoint("TOPLEFT", 0, 0)
  local account = W.Select(page, 160, { { value = "all", label = L.OV_ALL_ACCOUNTS } }, o.account, function(v) db.historyUI.account = v; changed() end)
  account:SetPoint("LEFT", kind, "RIGHT", 8, 0)
  local periods = {}
  for _, p in ipairs(ns.Gold.PERIODS) do periods[#periods + 1] = { value = p.key, label = L["OV_PERIOD_" .. p.key] } end
  local period = W.Select(page, 100, periods, o.period, function(v) db.historyUI.period = v; changed() end)
  period:SetPoint("LEFT", account, "RIGHT", 8, 0)
  local search = W.TextBox(page, 180, L.HI_SEARCH, function(text)
    db.historyUI.search = text ~= "" and text or nil
    ns.Debounce("HistorySearch", 0.3, changed)
  end, 40)
  search:SetPoint("LEFT", period, "RIGHT", 8, 0)

  local views, last = {}, nil
  for _, v in ipairs(UI_History.VIEWS) do
    local b = W.SubButton(page, L["HI_VIEW_" .. v], function()
      -- sökordet som ett klick på en rad satte försvinner när man går tillbaka
      if api.jumped and db.historyUI.search == api.jumped then db.historyUI.search = nil end
      api.jumped = nil
      db.historyUI.view = v
      changed()
    end)
    if last then b:SetPoint("LEFT", last, "RIGHT", 12, 0) else b:SetPoint("TOPLEFT", kind, "BOTTOMLEFT", 2, -6) end
    views[v], last = b, b
  end
  local summary = W.Label(page, "", "GameFontHighlight", "muted", "RIGHT")
  summary:SetPoint("TOPLEFT", last, "TOPRIGHT", 12, -7)
  summary:SetPoint("RIGHT", page, "RIGHT", -4, 0)
  summary:SetWordWrap(false)

  -- "2x Strange Dust, Lesser Magic Essence" (+ mynt)
  local function gotText(list, copper)
    local parts = {}
    for i, l in ipairs(list) do parts[i] = (l.qty > 1 and (l.qty .. "x ") or "") .. name(l.item) end
    if (copper or 0) > 0 then parts[#parts + 1] = money(copper) end
    return table.concat(parts, ", ")
  end
  -- "Copper Vein  The Barrens"; vid en tjänst är zonen spellen, och utan zon står sorten där
  local function sourceText(src, srcItem, zone, k)
    local text = not src and W.Colored("muted", sourceName(src, k)) or srcItem and name(srcItem) or src
    return text .. W.Colored("dim", "  " .. (zone or L["HI_K_" .. k]))
  end
  local function lootIcon(list, k)
    return list[1] and W.ItemIcon(list[1].item) or ICON .. (UI_History.ICONS[k] or COINS)
  end
  local function lootTip(tt, list, copper)
    for i = 1, math.min(12, #list) do
      local l = list[i]
      tt:AddDoubleLine(l.qty .. "x " .. name(l.item), l.worth > 0 and money(l.worth) or "-", 1, 1, 1, 0.8, 0.8, 0.8)
    end
    if #list > 12 then tt:AddLine(L.IT_MORE:format(#list - 12), 0.6, 0.6, 0.6) end
    if (copper or 0) > 0 then tt:AddDoubleLine(L.HI_COINS, money(copper), 1, 1, 1, 0.8, 0.8, 0.8) end
  end
  -- Klick: visa varje gång för raden. text = det som söks fram.
  local function showTimes(text)
    db.historyUI.view, db.historyUI.search = "times", text
    api.jumped = text
    search:ClearFocus()
    changed()
  end

  local items = W.Table(page, ITEMS, { sort = o.itemSort, noTitle = true, rowH = 28, headH = 22, font = "GameFontHighlight",
    onRow = ns.UI_Items.AddIcon,
    fillRow = function(row, it, x, w)
      ns.UI_Items.PlaceIcon(row, row.cells[1], x, w, it.item and W.ItemIcon(it.item) or ICON .. COINS)
    end,
    onClick = function(it, button)
      if button ~= "RightButton" and it.item then showTimes(ns.Ledger.ItemName(it.item)) end
    end,
    tooltipFn = function(it, tt)
      if it.item and tt.SetItemByID then
        ns.ItemTip.off = true
        pcall(tt.SetItemByID, tt, it.item)
        ns.ItemTip.off = nil
      else tt:AddLine(L.HI_COINS, 1, 0.82, 0.25) end
      local function n(v) return it.item and tostring(v) or money(v) end
      tt:AddLine(" ")
      tt:AddLine(L.HI_FROM, 1, 0.82, 0.25)
      for i = 1, math.min(8, #it.from) do
        local f = it.from[i]
        tt:AddDoubleLine(sourceText(f.src, nil, f.zone, f.kind), n(f.qty), 1, 1, 1, 1, 1, 1)
      end
      if #it.from > 8 then tt:AddLine(L.IT_MORE:format(#it.from - 8), 0.6, 0.6, 0.6) end
      tt:AddLine(" ")
      tt:AddLine(L.HI_WHO, 1, 0.82, 0.25)
      for i, h in ipairs(holders(it)) do if i <= 8 then tt:AddDoubleLine(charName(h.key), n(h.n), 1, 1, 1, 1, 1, 1) end end
      if it.item then tt:AddLine(L.HI_ROW_TIP, 0.6, 0.6, 0.6) end
    end })
  local groups = W.Table(page, GROUPS, { sort = o.groupSort, noTitle = true, rowH = 28, headH = 22, font = "GameFontHighlight",
    onRow = ns.UI_Items.AddIcon,
    fillRow = function(row, g, x, w)
      ns.UI_Items.PlaceIcon(row, row.cells[1], x, w, g.srcItem and W.ItemIcon(g.srcItem) or lootIcon(groupLoot(g), g.kind))
    end,
    onClick = function(g, button) if button ~= "RightButton" and g.src then showTimes(g.src) end end,
    tooltipFn = function(g, tt)
      tt:AddLine(sourceName(g.src, g.kind), 1, 0.82, 0.25)
      tt:AddLine(L["HI_K_" .. g.kind] .. (g.zone and ("  |  " .. g.zone) or ""), 0.8, 0.8, 0.8)
      lootTip(tt, groupLoot(g), g.copper)
      if g.src then tt:AddLine(L.HI_ROW_TIP, 0.6, 0.6, 0.6) end
    end })
  local list = W.Table(page, LIST, { sort = o.sort, noTitle = true, rowH = 28, headH = 22, font = "GameFontHighlight",
    onRow = ns.UI_Items.AddIcon,
    fillRow = function(row, r)
      local x, w = row:GetParent():Column("got")
      ns.UI_Items.PlaceIcon(row, row.cells[2], x, w, lootIcon(rowLoot(r), r.e.kind))
    end,
    tooltipFn = function(r, tt)
      local e = r.e
      tt:AddLine(sourceName(ns.History.Source(e), e.kind), 1, 0.82, 0.25)
      tt:AddLine(L["HI_K_" .. e.kind] .. (e.zone and ("  |  " .. e.zone) or ""), 0.8, 0.8, 0.8)
      lootTip(tt, rowLoot(r), e.copper)
      tt:AddLine(L.HI_VALUE_TIP, 0.6, 0.6, 0.6, true)
    end })
  local tables = { items = items, sources = groups, times = list }
  for _, t in pairs(tables) do
    t:SetPoint("TOPLEFT", kind, "BOTTOMLEFT", 0, -40)
    t:SetPoint("BOTTOMRIGHT", 0, 0)
  end

  local dash = W.Colored("dim", "-")
  local function worth(v) return (v or 0) > 0 and money(v) or dash end
  local function itemCell(it, key)
    if key == "item" then return it.item and name(it.item) or L.HI_COINS
    elseif key == "who" then
      local held = holders(it)
      return charName(held[1].key) .. (#held > 1 and W.Colored("dim", "  +" .. (#held - 1)) or "")
    elseif key == "times" then return tostring(it.times)
    elseif key == "qty" then return it.item and tostring(it.qty) or ""
    elseif key == "unit" then return it.item and worth(it.unit) or "" end
    return worth(it.value)
  end
  local function itemValue(it, key)
    if key == "item" then return (it.item and ns.Ledger.ItemName(it.item) or L.HI_COINS):lower()
    elseif key == "who" then return holders(it)[1].key:lower()
    elseif key == "qty" then return it.item and it.qty or 0 end
    return it[key] or 0
  end
  local function groupCell(g, key)
    if key == "src" then return sourceText(g.src, g.srcItem, g.zone, g.kind)
    elseif key == "got" then return gotText(groupLoot(g), g.copper)
    elseif key == "count" then return tostring(g.count) end
    return worth(g[key])
  end
  local function groupValue(g, key)
    if key == "src" then return sourceName(g.src, g.kind):lower()
    elseif key == "got" then return gotText(groupLoot(g), g.copper):gsub("|c%x%x%x%x%x%x%x%x", ""):lower() end
    return g[key] or 0
  end
  local function cell(r, key)
    local e = r.e
    if key == "when" then return date and date("%d %b %H:%M", e.t) or tostring(e.t)
    elseif key == "got" then return gotText(rowLoot(r), e.copper)
    elseif key == "src" then
      local src, srcItem = ns.History.Source(e)
      return sourceText(src, srcItem, e.zone, e.kind)
    elseif key == "char" then return charName(r.key) end
    return worth(r.value)
  end
  local function value(r, key)
    local e = r.e
    if key == "when" then return e.t
    elseif key == "got" then return rowLoot(r)[1] and ns.Ledger.ItemName(rowLoot(r)[1].item):lower() or ""
    elseif key == "src" then return sourceName(ns.History.Source(e), e.kind):lower()
    elseif key == "char" then return r.key:lower() end
    return r.value
  end

  function api.Refresh()
    db = ns.db
    o = db.historyUI
    local known = o.account == "all"
    account.options = { { value = "all", label = L.OV_ALL_ACCOUNTS } }
    for _, a in ipairs(UI_History.Accounts(db)) do
      account.options[#account.options + 1] = { value = a.id, label = a.label }
      if a.id == o.account then known = true end
    end
    if not known then o.account = "all" end
    if not tables[o.view] then o.view = "items" end
    kind:SetValue(o.what); account:SetValue(o.account); period:SetValue(o.period)
    if search:GetText() ~= (o.search or "") and not search:HasFocus() then search:SetValue(o.search or "") end
    for v, b in pairs(views) do b.on = v == o.view; b:Restyle(); tables[v]:SetShown(v == o.view) end

    local m = UI_History.Model(db, ns.Now())
    api.model = m
    local t = m.totals
    local text = L.HI_SUMMARY:format(t.count, W.FormatMoney(t.value), money(t.avg))
    if not ns.Prices.HasAuctionator() then text = W.Colored("warn", L.IT_NO_AUCTIONATOR) .. "   |   " .. text end
    summary:SetText(text)
    -- finns det något alls av sorten är det urvalet som är tomt, inte loggen
    local empty = L["HI_EMPTY_" .. o.what]
    if #m.rows == 0 and #ns.History.Rows(db, { kind = o.what ~= "all" and o.what or nil }) > 0 then empty = L.HI_NO_MATCH end
    if o.view == "items" then
      m.items = ns.History.PerItem(m.rows)
      items:Render(m.items, nil, itemCell, itemValue, empty)
    elseif o.view == "sources" then
      m.groups = ns.History.Grouped(m.rows)
      groups:Render(m.groups, nil, groupCell, groupValue, empty)
    else
      list:Render(m.rows, nil, cell, value, empty)
    end
  end
  api.OnShow = api.Refresh
  api.items, api.list, api.groups, api.summary, api.kind, api.account, api.period, api.search, api.views =
    items, list, groups, summary, kind, account, period, search, views
  api.Refresh()
  return api
end
