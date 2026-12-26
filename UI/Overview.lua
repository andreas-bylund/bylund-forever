local ADDON, ns = ...
-- Sidan "Gold: Summary" (nyckeln overview): guldet för det som är valt (alla konton, ett konto eller en karaktär) över en period.
--   Överst: väljare för konto, karaktär (när ett konto är valt) och period, samt "Per account" (en linje per konto).
--   Kort:   Gold on hand (antal karaktärer, föremålens värde), Change (per dag), Income och Spending (vart det kom från
--           och gick; alla grupper i tooltipen). Klick på Income eller Spending öppnar "Every change" för samma urval.
--   Graf:   W.Chart. I "Per account"-läget går varje konto att tända och släcka i raden under grafen.
--   Nederst: högsta och lägsta guldet under perioden, och ledgerns netto.
-- Valen sparas i db.overview.
local W, L, Store, Snap = ns.W, ns.L, ns.Store, ns.Snap
local UI_Overview = {}
ns.UI_Overview = UI_Overview

-- Färger för kontonas linjer (i den ordning kontona sorteras).
UI_Overview.COLORS = { { 1.00, 0.82, 0.27 }, { 0.35, 0.75, 1.00 }, { 0.45, 0.90, 0.50 }, { 1.00, 0.50, 0.45 },
  { 0.80, 0.60, 1.00 }, { 0.95, 0.65, 0.30 } }

local function money(v) return W.FormatMoney(v, true) end
local function signed(v)
  if not v then return "-" end
  local text = (v > 0 and "+" or "") .. W.FormatMoney(v, true)
  return W.Colored(v > 0 and "good" or v < 0 and "bad" or "dim", text)
end

-- Konton som har någon karaktär med guld eller ledgerposter: { { id, label }, ... } sorterat på namn.
function UI_Overview.Accounts(db)
  local seen, out = {}, {}
  local function add(key)
    local ch = Snap.Get(db, "char", key)
    local id = ch and ch.account
    if id and id ~= "" and not seen[id] then
      seen[id] = true
      out[#out + 1] = { id = id, label = ns.AccountLabel(id) }
    end
  end
  for key in pairs(Snap.All(db, "gold")) do add(key) end
  for _, key in ipairs(ns.Log.Keys(db, "ledger")) do add(key) end
  table.sort(out, function(a, b) return a.label:lower() < b.label:lower() end)
  return out
end

-- Det som ska ritas för valen i db.overview: scope, serier, nyckeltal.
function UI_Overview.Model(db, now)
  local o = db.overview
  local accounts = UI_Overview.Accounts(db)
  local known = false
  for _, a in ipairs(accounts) do if a.id == o.account then known = true end end
  if not known then o.account, o.char = "all", nil end
  if o.char and not Snap.Get(db, "gold", o.char) then o.char = nil end
  local scope = o.char and { key = o.char } or (o.account ~= "all" and { account = o.account }) or nil
  local period = ns.Gold.PeriodStart(db, scope, o.period, now)
  local from = math.max(period, ns.Gold.PeriodStart(db, scope, "all", now))   -- grafen börjar där historiken börjar
  local total, count = ns.Gold.Total(db, scope)
  local points = ns.Gold.Series(db, scope, from, now)
  local m = { scope = scope, accounts = accounts, from = from, to = now, total = total, count = count,
    points = points, stats = ns.Gold.Stats(points), series = {} }
  -- inkomst och utgift ur ledgern för samma urval och period ("All time" = allt som finns)
  m.ledger = ns.Ledger.Totals(ns.Ledger.Rows(db, { scope = scope, from = o.period ~= "all" and period or nil }))
  m.perAccount = o.perAccount and not scope and #accounts > 1
  if m.perAccount then
    for i, a in ipairs(accounts) do
      a.color = UI_Overview.COLORS[(i - 1) % #UI_Overview.COLORS + 1]
      if not o.off[a.id] then
        m.series[#m.series + 1] = { label = a.label, color = a.color, points = ns.Gold.Series(db, { account = a.id }, from, now) }
      end
    end
  else
    m.series[1] = { label = L.OV_GOLD, color = "title", points = points }
    -- värdet av föremålen över tid (ItemHistory): för alla konton eller ett konto, inte för en enskild karaktär
    if o.items and not o.char then
      local ip = ns.ItemHistory.ValueSeries(db, scope and scope.account or nil, from, now)
      if #ip > 0 then m.series[2] = { label = L.OV_ITEMS_LINE, color = "good", points = ip } end
    end
  end
  return m
end

-- Grupperna på inkomst- eller utgiftssidan, störst först: { { group, v }, ... }.
function UI_Overview.Groups(totals, side)
  local list = {}
  for group, g in pairs(totals.byGroup) do
    if g[side] > 0 then list[#list + 1] = { group = group, v = g[side] } end
  end
  table.sort(list, function(a, b) if a.v ~= b.v then return a.v > b.v end return a.group < b.group end)
  return list
end

-- "Mostly Auction house (71%)", eller en tom text när inget finns.
function UI_Overview.Mostly(totals, side)
  local top = UI_Overview.Groups(totals, side)[1]
  if not top then return "" end
  return L.OV_MOSTLY:format(L["LG_G_" .. top.group], math.floor(100 * top.v / math.max(1, totals[side]) + 0.5))
end

-- Kort med rubrik, värde och en rad under; sidan för en karaktär har samma.
local CARD_H = 72
UI_Overview.CARD_H = CARD_H
function UI_Overview.Card(parent, title, onClick)
  local p = W.Panel(parent, "right")
  p:SetHeight(CARD_H)
  p.title = W.Label(p, title, "GameFontHighlightSmall", "muted")
  p.title:SetPoint("TOPLEFT", 12, -10)
  p.value = W.Label(p, "", "GameFontNormalLarge", "text")
  p.value:SetPoint("TOPLEFT", 12, -27)
  p.sub = W.Label(p, "", "GameFontHighlightSmall", "dim")
  p.sub:SetPoint("BOTTOMLEFT", 12, 10); p.sub:SetPoint("RIGHT", -8, 0)
  p.sub:SetJustifyH("LEFT"); p.sub:SetWordWrap(false)
  if onClick then
    p.hit = CreateFrame("Button", nil, p)
    p.hit:SetAllPoints()
    p.hit:SetHighlightTexture(W.HIGHLIGHT, "ADD")
    p.hit:SetScript("OnClick", onClick)
    p.hit:SetScript("OnLeave", function() GameTooltip:Hide() end)
  end
  return p
end

-- Korten sida vid sida, lika breda.
function UI_Overview.LayoutCards(row, list)
  local w = (row:GetWidth() or 0)
  if w < 100 then w = 900 end
  local each = (w - 10 * (#list - 1)) / #list
  for i, c in ipairs(list) do
    c:ClearAllPoints()
    c:SetPoint("TOPLEFT", row, "TOPLEFT", (i - 1) * (each + 10), 0)
    c:SetWidth(each)
  end
end

function UI_Overview.Build(page)
  local db = ns.db
  local api = {}
  local function changed() api.Refresh() end

  -- väljare
  local account = W.Select(page, 170, { { value = "all", label = L.OV_ALL_ACCOUNTS } }, db.overview.account, function(v)
    db.overview.account, db.overview.char = v, nil
    changed()
  end)
  account:SetPoint("TOPLEFT", 0, 0)
  local char = W.Select(page, 190, { { value = "", label = L.OV_ALL_CHARS } }, "", function(v)
    db.overview.char = v ~= "" and v or nil
    changed()
  end)
  char:SetPoint("LEFT", account, "RIGHT", 8, 0)
  local periods = {}
  for _, p in ipairs(ns.Gold.PERIODS) do periods[#periods + 1] = { value = p.key, label = L["OV_PERIOD_" .. p.key] } end
  local period = W.Select(page, 110, periods, db.overview.period, function(v) db.overview.period = v; changed() end)
  period:SetPoint("TOPRIGHT", 0, 0)
  local per = W.Checkbox(page, L.OV_PER_ACCOUNT, db.overview.perAccount, function(v) db.overview.perAccount = v; changed() end,
    L.OV_PER_ACCOUNT_TIP)
  per:SetPoint("LEFT", char, "RIGHT", 14, 0)

  local items = W.Checkbox(page, L.OV_ITEMS_LINE, db.overview.items, function(v) db.overview.items = v; changed() end,
    L.OV_ITEMS_LINE_TIP)
  items:SetPoint("RIGHT", period, "LEFT", -110, 0)

  -- kort
  local function toLedger()   -- "Every change" för samma konto och period
    if not ns.UI.TabOn("ledger") then return end
    local o, l = db.overview, db.ledgerUI
    l.account, l.period, l.group, l.min = o.account, o.period, "all", 0
    l.search = o.char
    ns.UI:ShowTab("ledger")
  end
  local row = CreateFrame("Frame", nil, page)
  row:SetPoint("TOPLEFT", account, "BOTTOMLEFT", 0, -10)
  row:SetPoint("RIGHT", page, "RIGHT", 0, 0)
  row:SetHeight(CARD_H)
  local card = UI_Overview.Card
  local cards = { total = card(row, L.OV_GOLD), change = card(row, L.OV_CHANGE),
    income = card(row, L.OV_INCOME, toLedger), spending = card(row, L.OV_SPENDING, toLedger) }
  local function layoutCards() UI_Overview.LayoutCards(row, { cards.total, cards.change, cards.income, cards.spending }) end
  row:SetScript("OnSizeChanged", function() layoutCards() end)
  layoutCards()
  for _, side in ipairs({ "income", "spending" }) do
    cards[side].hit:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
      GameTooltip:AddLine(side == "income" and L.OV_INCOME or L.OV_SPENDING, 1, 0.82, 0.25)
      local list = UI_Overview.Groups(api.model.ledger, side)
      for _, g in ipairs(list) do GameTooltip:AddDoubleLine(L["LG_G_" .. g.group], money(g.v), 0.9, 0.9, 0.9, 1, 1, 1) end
      if #list == 0 then GameTooltip:AddLine(L.OV_NO_ENTRIES, 0.8, 0.8, 0.8) end
      if ns.UI.TabOn("ledger") then GameTooltip:AddLine(L.OV_CARD_TIP, 0.6, 0.6, 0.6) end
      GameTooltip:Show()
    end)
  end

  -- nederst: periodens ytterligheter
  local foot = W.Label(page, "", "GameFontHighlight", "muted")
  foot:SetPoint("BOTTOMLEFT", 4, 4); foot:SetPoint("RIGHT", -4, 0)
  foot:SetWordWrap(false)

  -- förklaring (per konto): en kryssruta per konto, i kontots färg
  local legend = CreateFrame("Frame", nil, page)
  legend:SetPoint("BOTTOMLEFT", 0, 24); legend:SetPoint("BOTTOMRIGHT", 0, 24)
  legend:SetHeight(24)
  local legendBoxes = {}

  local chart = W.Chart(page, { formatValue = money, emptyText = L.OV_EMPTY })
  chart:SetPoint("TOPLEFT", row, "BOTTOMLEFT", 0, -10)
  chart:SetPoint("BOTTOMRIGHT", legend, "TOPRIGHT", 0, 4)

  local function fillLegend(m)
    for _, b in ipairs(legendBoxes) do b:Hide() end
    legend:SetHeight(m.perAccount and 24 or 1)
    if not m.perAccount then return end
    local x = 0
    for i, a in ipairs(m.accounts) do
      local b = legendBoxes[i]
      if not b then
        b = W.Checkbox(legend, "", true, function(v, self)
          db.overview.off[self.accountId] = (not v) or nil
          changed()
        end)
        legendBoxes[i] = b
      end
      b.accountId = a.id
      b:ClearAllPoints()
      b:SetPoint("LEFT", legend, "LEFT", x, 0)
      b.label:SetText(W.Colored(a.color, a.label) .. W.Colored("dim", "  " .. money(ns.Gold.Total(db, { account = a.id }))))
      b:SetValue(not db.overview.off[a.id])
      b:Show()
      x = x + 40 + math.max(120, (b.label.GetStringWidth and b.label:GetStringWidth() or 0) or 120)
    end
  end

  function api.Refresh()
    db = ns.db
    local o = db.overview
    local m = UI_Overview.Model(db, ns.Now())
    api.model = m
    -- väljarnas innehåll följer datan
    account.options = { { value = "all", label = L.OV_ALL_ACCOUNTS } }
    for _, a in ipairs(m.accounts) do account.options[#account.options + 1] = { value = a.id, label = a.label } end
    account:SetValue(o.account)
    char.options = { { value = "", label = L.OV_ALL_CHARS } }
    if o.account ~= "all" then
      for _, key in ipairs(ns.Gold.Keys(db, { account = o.account })) do
        char.options[#char.options + 1] = { value = key, label = key }
      end
    end
    char:SetValue(o.char or "")
    char:SetShown(o.account ~= "all")
    per:ClearAllPoints()
    per:SetPoint("LEFT", o.account ~= "all" and char or account, "RIGHT", 14, 0)
    per:SetShown(o.account == "all" and #m.accounts > 1)
    per:SetValue(o.perAccount)
    period:SetValue(o.period)
    items:SetValue(o.items == true)
    items:SetShown(not o.char)

    local s, lt = m.stats, m.ledger
    m.items = ns.Inventory.Value(db, m.scope)   -- med det här kontots priser
    local parts = {}
    if m.count > 0 and not o.char then parts[1] = ns.Plural(m.count, L.CHARACTER, L.CHARACTERS) end
    if m.items > 0 then parts[#parts + 1] = L.CHARS_TOTAL_ITEMS:format(money(m.items)) end
    cards.total.value:SetText(m.count > 0 and W.FormatMoney(m.total) or "-")
    cards.total.sub:SetText(table.concat(parts, "  |  "))
    cards.change.value:SetText(s and signed(s.change) or "-")
    cards.change.sub:SetText(s and s.perDay and L.OV_PER_DAY:format((s.perDay > 0 and "+" or "") .. money(s.perDay)) or "")
    cards.income.value:SetText(W.Colored(lt.income > 0 and "good" or "dim", money(lt.income)))
    cards.spending.value:SetText(W.Colored(lt.spending > 0 and "bad" or "dim", money(lt.spending)))
    cards.income.sub:SetText(UI_Overview.Mostly(lt, "income"))
    cards.spending.sub:SetText(UI_Overview.Mostly(lt, "spending"))
    foot:SetText(s and L.OV_FOOT:format(W.Colored("text", money(s.high)), W.Colored("text", money(s.low)), signed(lt.net)) or "")

    fillLegend(m)
    chart:SetData(m.series, m.from, m.to)
  end
  api.OnShow = api.Refresh
  api.chart, api.cards, api.account, api.char, api.period, api.per = chart, cards, account, char, period, per
  api.items = items
  api.legend, api.foot = legendBoxes, foot
  api.Refresh()
  return api
end
