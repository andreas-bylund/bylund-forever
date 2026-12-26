local ADDON, ns = ...
-- Två sidor i avsnittet Gold, med samma väljare överst (konto, period, grupp, sökruta, minsta belopp; db.ledgerUI):
--   "Every change" (nyckeln ledger): varje transaktion på alla konton (Ledger.lua): When, What, Type, Character, With,
--       Qty, Gold. Ikonen är föremålets eller gruppens. Hover på en rad med föremål visar föremålet.
--   "By item" (nyckeln byitem): samma poster summerade per föremål: Sold, Earned, Bought, Spent, Net. Klick visar
--       föremålets poster på "Every change".
-- Raden under väljarna: Income, Spending, Net och hur mycket som bara flyttats mellan egna karaktärer.
local W, L, Snap = ns.W, ns.L, ns.Snap
local UI_Ledger = {}
ns.UI_Ledger = UI_Ledger

local function money(v) return W.FormatMoney(v, true) end
local function signed(v)
  if not v or v == 0 then return W.Colored("dim", money(0)) end
  return W.Colored(v > 0 and "good" or "bad", (v > 0 and "+" or "") .. money(v))
end

local LIST = {
  { key = "when", label = L.LG_WHEN, w = 100, defaultDesc = true },
  { key = "item", label = L.LG_WHAT, w = 0 },
  { key = "type", label = L.LG_TYPE, w = 124 },
  { key = "char", label = L.LG_CHAR, w = 134 },
  { key = "who", label = L.LG_WHO, w = 124 },
  { key = "qty", label = L.LG_QTY, w = 40, align = "RIGHT", defaultDesc = true },
  { key = "gold", label = L.LG_GOLD, w = 104, align = "RIGHT", defaultDesc = true },
}
local ITEMS = {
  { key = "item", label = L.LG_ITEM, w = 0 },
  { key = "sold", label = L.LG_SOLD, w = 70, align = "RIGHT", defaultDesc = true },
  { key = "earned", label = L.LG_EARNED, w = 110, align = "RIGHT", defaultDesc = true },
  { key = "bought", label = L.LG_BOUGHT, w = 70, align = "RIGHT", defaultDesc = true },
  { key = "spent", label = L.LG_SPENT, w = 110, align = "RIGHT", defaultDesc = true },
  { key = "net", label = L.LG_NET, w = 110, align = "RIGHT", defaultDesc = true },
}

-- Minsta belopp (koppar) som en rad måste vara värd, åt båda håll: små poster göms så de stora syns.
UI_Ledger.MIN = { 0, 10000, 100000, 1000000, 10000000 }

local ICON = "Interface\\Icons\\"
UI_Ledger.ICONS = { ah = "INV_Misc_Coin_02", vendor = "INV_Misc_Bag_10", mail = "INV_Letter_15", quest = "INV_Misc_Note_01",
  loot = "INV_Misc_Coin_01", trade = "INV_Misc_Coin_04", service = "Ability_Mount_Gryphon_01", transfer = "INV_Letter_11",
  other = "INV_Misc_QuestionMark" }
UI_Ledger.TYPE_ICONS = { RP = "Trade_BlackSmithing", TR = "INV_Misc_Book_09" }
-- Föremålets ikon, annars en för sorten.
function UI_Ledger.Icon(item, code, group)
  if item then return W.ItemIcon(item) end
  return ICON .. (UI_Ledger.TYPE_ICONS[code] or UI_Ledger.ICONS[group] or UI_Ledger.ICONS.other)
end

function UI_Ledger.TypeLabel(code) return L["LG_T_" .. tostring(code)] or tostring(code) end

-- Raderna för valen i db.ledgerUI, plus summorna.
function UI_Ledger.Model(db, now)
  local o = db.ledgerUI
  local scope = o.account ~= "all" and { account = o.account } or nil
  local from
  for _, p in ipairs(ns.Gold.PERIODS) do
    if p.key == o.period and p.seconds then from = now - p.seconds end
  end
  local rows = ns.Ledger.Rows(db, { scope = scope, from = from, group = o.group, search = o.search, min = tonumber(o.min) or 0 })
  return { rows = rows, totals = ns.Ledger.Totals(rows), from = from }
end

-- Vad en rad gällde: föremålet, annars sorten.
function UI_Ledger.What(r)
  if r.e.item then return ns.Ledger.ItemName(r.e.item) end
  return r.e.name and r.e.name ~= "" and r.e.name or UI_Ledger.TypeLabel(r.e.type)
end
local what = UI_Ledger.What
-- Kolumnen Type: sorten, eller gruppen när sorten redan står under What (tom när de heter samma sak).
local function kind(r)
  local label = UI_Ledger.TypeLabel(r.e.type)
  if what(r) ~= label then return label end
  local group = L["LG_G_" .. r.group]
  return group ~= label and group or ""
end

-- perItem = sidan "By item".
function UI_Ledger.Build(page, perItem)
  local db = ns.db
  local api = {}
  local o = db.ledgerUI
  local function changed() api.Refresh() end

  local account = W.Select(page, 160, { { value = "all", label = L.OV_ALL_ACCOUNTS } }, o.account, function(v) db.ledgerUI.account = v; changed() end)
  account:SetPoint("TOPLEFT", 0, 0)
  local periods = {}
  for _, p in ipairs(ns.Gold.PERIODS) do periods[#periods + 1] = { value = p.key, label = L["OV_PERIOD_" .. p.key] } end
  local period = W.Select(page, 100, periods, o.period, function(v) db.ledgerUI.period = v; changed() end)
  period:SetPoint("LEFT", account, "RIGHT", 8, 0)
  local groups = { { value = "all", label = L.LG_G_all } }
  for _, g in ipairs(ns.Ledger.GROUPS) do groups[#groups + 1] = { value = g, label = L["LG_G_" .. g] } end
  local group = W.Select(page, 150, groups, o.group, function(v) db.ledgerUI.group = v; changed() end)
  group:SetPoint("LEFT", period, "RIGHT", 8, 0)
  local search = W.TextBox(page, 140, L.LG_SEARCH, function(text)
    db.ledgerUI.search = text ~= "" and text or nil
    ns.Debounce(perItem and "LedgerItemSearch" or "LedgerSearch", 0.3, changed)
  end, 40)
  search:SetPoint("LEFT", group, "RIGHT", 8, 0)
  local mins = {}
  for _, v in ipairs(UI_Ledger.MIN) do
    mins[#mins + 1] = { value = v, label = v == 0 and L.LG_MIN_ANY or L.LG_MIN:format(math.floor(v / 10000)) }
  end
  local min = W.Select(page, 110, mins, tonumber(o.min) or 0, function(v) db.ledgerUI.min = v; changed() end)
  min:SetPoint("LEFT", search, "RIGHT", 8, 0)
  W.Tooltip(min, L.LG_MIN_TITLE, L.LG_MIN_TIP)

  local summary = W.Label(page, "", "GameFontHighlight", "text")
  summary:SetPoint("TOPLEFT", account, "BOTTOMLEFT", 4, -8)
  summary:SetPoint("RIGHT", page, "RIGHT", -4, 0)
  summary:SetJustifyH("LEFT")
  summary:SetWordWrap(false)

  local function named() ns.Debounce(perItem and "LedgerItemNames" or "LedgerNames", 0.5, changed) end
  local function itemTip(item, tt)
    if item and tt.SetItemByID then pcall(tt.SetItemByID, tt, item) end
  end

  local function listCell(r, key)
    local e = r.e
    if key == "when" then return date and date("%d %b %H:%M", e.t) or tostring(e.t)
    elseif key == "item" then return e.item and ns.UI_Items.Name(e.item, named) or what(r)
    elseif key == "type" then return W.Colored("muted", kind(r)) .. (r.pending and W.Colored("dim", " *") or "")
    elseif key == "char" then
      local ch = Snap.Get(db, "char", r.key)
      return ns.UI_Characters.ClassColor(ch and ch.class) .. r.key .. "|r"
    elseif key == "who" then
      local own = e.who and Snap.Get(db, "char", e.who)   -- en egen karaktär får sin klassfärg
      return own and ns.UI_Characters.ClassColor(own.class) .. e.who .. "|r" or e.who or ""
    elseif key == "qty" then return (e.qty and e.qty > 0 and (e.item or e.name)) and tostring(e.qty) or ""
    elseif key == "gold" then return r.group == "transfer" and W.Colored("dim", (e.copper > 0 and "+" or "") .. money(e.copper)) or signed(e.copper) end
    return ""
  end
  local function listValue(r, key)
    local e = r.e
    if key == "when" then return e.t
    elseif key == "item" then return what(r):lower()
    elseif key == "type" then return kind(r)
    elseif key == "char" then return r.key:lower()
    elseif key == "who" then return (e.who or ""):lower()
    elseif key == "qty" then return e.qty or 0
    elseif key == "gold" then return e.copper or 0 end
  end
  local function itemCell(it, key)
    if key == "item" then return it.item and ns.UI_Items.Name(it.item, named) or it.name or ""
    elseif key == "sold" or key == "bought" then return it[key] > 0 and tostring(it[key]) or ""
    elseif key == "earned" then return it.earned > 0 and money(it.earned) or ""
    elseif key == "spent" then return it.spent > 0 and money(it.spent) or ""
    elseif key == "net" then return signed(it.net) end
    return ""
  end
  local function itemValue(it, key)
    if key == "item" then return (it.item and ns.Ledger.ItemName(it.item) or it.name or ""):lower() end
    return it[key] or 0
  end

  local list
  if perItem then
    list = W.Table(page, ITEMS, { sort = db.ledgerUI.itemSort, noTitle = true, rowH = 28, headH = 22, font = "GameFontHighlight",
      rowTip = L.LG_ITEM_TIP,
      onClick = function(it, button)
        if button == "RightButton" then return end
        db.ledgerUI.search = it.item and ns.Ledger.ItemName(it.item) or it.name
        ns.UI:ShowTab("ledger")
      end,
      onRow = ns.UI_Items.AddIcon,
      fillRow = function(row, it, x, w) ns.UI_Items.PlaceIcon(row, row.cells[1], x, w, UI_Ledger.Icon(it.item, nil, "other")) end,
      tooltipFn = function(it, tt) if it.item then itemTip(it.item, tt) else tt:AddLine(it.name or "", 1, 0.82, 0.25) end end })
  else
    list = W.Table(page, LIST, { sort = db.ledgerUI.sort, noTitle = true, rowH = 28, headH = 22, font = "GameFontHighlight",
      onRow = ns.UI_Items.AddIcon,
      fillRow = function(row, r)
        local x, w = row:GetParent():Column("item")
        ns.UI_Items.PlaceIcon(row, row.cells[2], x, w, UI_Ledger.Icon(r.e.item, r.e.type, r.group))
      end,
      tooltipFn = function(r, tt)
        if r.e.item then itemTip(r.e.item, tt) return end
        tt:AddLine(UI_Ledger.TypeLabel(r.e.type), 1, 0.82, 0.25)
        tt:AddLine(r.key .. "  |  " .. (date and date("%Y-%m-%d %H:%M", r.e.t) or ""), 0.8, 0.8, 0.8)
        if r.pending then tt:AddLine(L.LG_PENDING_TIP, 0.8, 0.8, 0.8, true) end
      end })
  end
  list:SetPoint("TOPLEFT", summary, "BOTTOMLEFT", -4, -8)
  list:SetPoint("BOTTOMRIGHT", 0, 0)

  function api.Refresh()
    db = ns.db
    o = db.ledgerUI
    local accounts = ns.UI_Overview.Accounts(db)
    local known = o.account == "all"
    account.options = { { value = "all", label = L.OV_ALL_ACCOUNTS } }
    for _, a in ipairs(accounts) do
      account.options[#account.options + 1] = { value = a.id, label = a.label }
      if a.id == o.account then known = true end
    end
    if not known then o.account = "all" end
    account:SetValue(o.account); period:SetValue(o.period); group:SetValue(o.group); min:SetValue(tonumber(o.min) or 0)
    -- sökordet är gemensamt för sidorna och sparas: visa det alltid, annars döljs rader utan att det syns varför
    if search:GetText() ~= (o.search or "") and not search:HasFocus() then search:SetValue(o.search or "") end

    local m = UI_Ledger.Model(db, ns.Now())
    api.model = m
    local t = m.totals
    local text = L.LG_SUMMARY:format(W.Colored("good", money(t.income)), W.Colored("bad", money(t.spending)), signed(t.net), #m.rows)
    if t.moved > 0 then text = text .. L.LG_SUMMARY_MOVED:format(money(t.moved)) end
    summary:SetText(text)
    if perItem then
      m.items = ns.Ledger.PerItem(m.rows)
      list:Render(m.items, nil, itemCell, itemValue, L.LG_EMPTY_ITEMS)
    else
      list:Render(m.rows, nil, listCell, listValue, L.LG_EMPTY)
    end
  end
  api.OnShow = api.Refresh
  api.list, api.summary, api.account, api.period, api.group, api.search = list, summary, account, period, group, search
  api.min = min
  api.Refresh()
  return api
end
