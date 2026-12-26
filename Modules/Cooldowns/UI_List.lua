local ADDON, root = ...
local ns = root.CD   -- modulens namnrymd (Modules\Module.lua); koden nedan kommer från CraftCooldowns
-- Sidan "Crafting": en rad per karaktär och cooldown i samma stil som Everyone (UI\Characters.lua), med en stapel för
-- hur långt cooldownen har kommit. Kolumnerna går att sortera (sparas i db.ui.sort); "By account" håller ihop varje
-- kontos karaktärer och sorterar inom kontot. Klick visar receptet i grafen, högerklick ger karaktärens meny, tooltipen
-- visar källa och ålder. Överst: Ready only, Short cooldowns, By account, Price graph. Avläsningen sker av sig själv.
local W, L, Store = ns.W, ns.L, ns.Store
local UI_List = {}
ns.UI_List = UI_List

function UI_List.ClassColor(class)
  local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
  if c and c.colorStr then return "|c" .. c.colorStr end
  return "|cffffffff"
end
local classColor = UI_List.ClassColor

-- Lokal klocktid för en servertid, t.ex. "Tue 22:51" (servertid och lokal tid är samma epoch).
function UI_List.Clock(serverTime)
  if not date or not serverTime or serverTime <= 0 then return "" end
  return date("%a %H:%M", serverTime)
end

local function spellName(id)
  if C_Spell and C_Spell.GetSpellName then
    local ok, n = pcall(C_Spell.GetSpellName, id)
    if ok and n then return n end
  end
  return "spell " .. tostring(id)
end

local function leftText(e)
  if e.unknown then return W.Colored("dim", L.UNKNOWN) end
  if e.ready then return W.Colored("good", L.READY) end
  return W.Colored("warn", Store.FormatRemaining(e.remaining) .. (e.cd.estimate and "*" or ""))
end

local COLUMNS = {
  { key = "char", label = L.COL_CHARACTER, w = 0 },
  { key = "left", label = "    " .. L.COL_COOLDOWN, w = 220, tip = L.COL_LEFT_TIP },
  { key = "profit", label = L.COL_PROFIT, w = 72, align = "RIGHT", defaultDesc = true, tip = L.COL_PROFIT_TIP },
  { key = "perday", label = L.COL_PERDAY, w = 76, align = "RIGHT", defaultDesc = true, tip = L.COL_PERDAY_TIP },
  { key = "at", label = L.COL_AT, w = 90, align = "RIGHT" },
}

-- Hur långt cooldownen har kommit, 0-1: tiden kvar mot längden på det recept som senast användes (annars gruppens
-- längsta). nil när tiden inte är känd.
function UI_List.Progress(e)
  if e.unknown then return nil end
  if e.ready then return 1 end
  local sec
  for _, s in ipairs(e.def.spells) do if s[1] == e.cd.spellID then sec = s[3] end end
  sec = sec or e.def.spells[1][3]
  if not sec or sec <= 0 then return nil end
  return math.max(0, math.min(1, 1 - e.remaining / sec))
end

-- Sammanfattning av cooldowns (alla, oavsett "Ready only") till dagens priser:
--   total, ready = antal; readyProfit = vinsten i dem som är klara nu; perDay = guld per dag om varje cooldown
--   används så fort den är klar (bara de som går med vinst); priced = hur många som har ett pris;
--   next = den som blir klar härnäst; best = den som ger mest guld per dag.
function UI_List.Summary(entries)
  local s = { total = #entries, ready = 0, readyProfit = 0, perDay = 0, priced = 0 }
  for _, e in ipairs(entries) do
    local b = e.profit and not e.profit.skillUp and e.profit.best or nil
    if e.ready then s.ready = s.ready + 1 end
    if b and b.profit then
      s.priced = s.priced + 1
      if b.profit > 0 then
        if e.ready then s.readyProfit = s.readyProfit + b.profit end
        s.perDay = s.perDay + (b.perDay or 0)
        if not s.best or (b.perDay or 0) > (s.best.profit.best.perDay or 0) then s.best = e end
      end
    end
    if not e.ready and not e.unknown and (not s.next or e.remaining < s.next.remaining) then s.next = e end
  end
  return s
end

-- Receptet en rad står för i diagrammet: det bästa till dagens priser, annars det första karaktären kan.
function UI_List.RecipeOf(e, isPlayer)
  local p = e.profit
  local r = p and (p.best or (p.list and p.list[1]))
  if r then return { spellID = r.spellID, name = r.name, sec = r.sec } end
  local s = (ns.Prices.KnownSpells(e.def, e.cd, isPlayer))[1]
  if not s or not (s[4] or e.def.essences) then return nil end
  return { spellID = s[1], name = e.def.essences and e.def.name or (s[2] or ""):gsub("^Transmute: ", ""), sec = s[3] }
end

-- Recepten bakom varje rad, för PriceLog.TotalSeries: { { { spellID, sekunder }, ... }, ... }. Dedicated Study
-- som höjer ett yrke (inget guld) tas inte med.
function UI_List.Groups(entries, playerKey)
  local groups = {}
  for _, e in ipairs(entries) do
    local isPlayer = e.key == playerKey
    local g = {}
    if e.def.essences then
      if not ns.Prices.Essences(e.def, e.cd, isPlayer).skillUp then g[1] = { e.def.spells[1][1], e.def.spells[1][3] } end
    else
      for _, s in ipairs((ns.Prices.KnownSpells(e.def, e.cd, isPlayer))) do
        if s[4] then g[#g + 1] = { s[1], s[3] } end
      end
    end
    if #g > 0 then groups[#groups + 1] = g end
  end
  return groups
end

local function card(parent, title, tip)
  local p = W.Panel(parent, "row")
  p:SetHeight(50)
  p.title = W.Label(p, title, "GameFontHighlightSmall", "dim")
  p.title:SetPoint("TOPLEFT", 10, -8)
  p.value = W.Label(p, "", "GameFontNormalLarge", "text")
  p.value:SetPoint("BOTTOMLEFT", 10, 9)
  p.value:SetPoint("RIGHT", -6, 0)
  p.value:SetJustifyH("LEFT")
  p.value:SetWordWrap(false)
  if tip then W.Tooltip(p, title, tip) end
  return p
end

function UI_List.Build(page)
  local db = ns.db
  local top = CreateFrame("Frame", nil, page)
  top:SetPoint("TOPLEFT"); top:SetPoint("TOPRIGHT"); top:SetHeight(26)

  local readyOnly = W.Checkbox(top, L.READY_ONLY, db.settings.readyOnly, function(v)
    db.settings.readyOnly = v; ns:Fire("DataChanged")
  end)
  readyOnly:SetPoint("LEFT", 0, 0)
  local short = W.Checkbox(top, L.SHOW_SHORT, db.settings.showShort, function(v)
    db.settings.showShort = v; ns:Fire("DataChanged")
  end, L.SHOW_SHORT_TIP)
  short:SetPoint("LEFT", readyOnly, "RIGHT", 96, 0)
  local group = W.Checkbox(top, L.GROUP_ACCOUNT, db.ui.groupByAccount, function(v)
    db.ui.groupByAccount = v; ns:Fire("DataChanged")
  end, L.GROUP_ACCOUNT_TIP)
  group:SetPoint("LEFT", short, "RIGHT", 226, 0)
  db.ui.chart = db.ui.chart or { show = true, period = "30d" }
  local graph = W.Checkbox(top, L.SHOW_CHART, db.ui.chart.show, function(v)
    db.ui.chart.show = v; ns:Fire("DataChanged")
  end, L.SHOW_CHART_TIP)
  graph:SetPoint("LEFT", short, "RIGHT", 120, 0)

  local C = ns.UI_Characters
  local playerKey, selected, refresh, tbl
  tbl = W.Table(page, COLUMNS, {
    sort = db.ui.sort, defaultSort = { key = "left", desc = false }, noTitle = true, rowH = 36, headH = 22,
    font = "GameFontHighlight", rowTip = L.ROW_TIP,
    onRow = C.CreateRow,
    fillRow = function(r, e, x, w)
      C.FillRow(r, x, w, e.key, e.char)
      C.FillMeter(r, tbl, "left", UI_List.Progress(e), e.def.name, leftText(e), e.ready and "good" or "title")
    end,
    onClick = function(e, button, row)
      if button ~= "RightButton" then
        -- vänsterklick: diagrammet visar radens recept (klick igen = alla cooldowns)
        local r = UI_List.RecipeOf(e, e.key == playerKey)
        if r and selected and selected.spellID == r.spellID then selected = nil else selected = r end
        refresh()
        return
      end
      C.ShowMenu(e, row)
    end,
    tooltipFn = function(e, tt)
      tt:AddLine(e.char.name .. " - " .. e.def.name, 1, 0.82, 0.25)
      tt:AddLine(ns.AccountLabel(e.char.account) .. (e.key == playerKey and (", " .. L.THIS_CHAR) or ""), 0.8, 0.8, 0.8)
      if e.cd.spellID then tt:AddLine(L.TIP_SPELL:format(spellName(e.cd.spellID)), 0.8, 0.8, 0.8) end
      if e.def.legacy and L["TIP_" .. e.def.key] then tt:AddLine(L["TIP_" .. e.def.key], 0.8, 0.8, 0.8, true) end
      tt:AddLine(L.TIP_UPDATED:format(W.Ago(e.char.updatedAt, ns.Now()), UI_List.Clock(e.char.updatedAt)), 0.8, 0.8, 0.8)
      if e.cd.estimate then tt:AddLine(L.TIP_ESTIMATE, 1, 0.82, 0.25, true) end
      if e.unknown then tt:AddLine(L.TIP_UNKNOWN, 1, 0.82, 0.25, true) end
      ns.Prices.AddTooltip(tt, e, e.key == playerKey)
    end,
  })
  -- korten: sammanfattning till dagens priser
  local row = CreateFrame("Frame", nil, page)
  row:SetPoint("TOPLEFT", top, "BOTTOMLEFT", 0, -6)
  row:SetPoint("RIGHT", page, "RIGHT", 0, 0)
  row:SetHeight(50)
  local names = { "ready", "perDay", "perWeek", "next", "best" }
  local cards = {}
  for _, name in ipairs(names) do cards[name] = card(row, L["SUM_" .. name], L["SUM_" .. name .. "_TIP"]) end
  local function layoutCards()
    local w = row:GetWidth() or 0
    if w < 100 then w = 900 end
    local each = (w - 8 * (#names - 1)) / #names
    for i, name in ipairs(names) do
      cards[name]:ClearAllPoints()
      cards[name]:SetPoint("TOPLEFT", row, "TOPLEFT", (i - 1) * (each + 8), 0)
      cards[name]:SetWidth(each)
    end
  end
  row:SetScript("OnSizeChanged", layoutCards)
  layoutCards()
  -- diagrammet: guld per dag över tid, eller ett recepts vinst, pris och materialkostnad
  local head = CreateFrame("Frame", nil, page)
  head:SetPoint("TOPLEFT", row, "BOTTOMLEFT", 0, -8)
  head:SetPoint("RIGHT", page, "RIGHT", 0, 0)
  head:SetHeight(22)
  local periods = {}
  for _, p in ipairs(ns.PriceLog.PERIODS) do periods[#periods + 1] = { value = p.key, label = L["CHART_PERIOD_" .. p.key] } end
  local period = W.Select(head, 100, periods, db.ui.chart.period, function(v)
    db.ui.chart.period = v; ns:Fire("DataChanged")
  end)
  period:SetPoint("RIGHT", 0, 0)
  local showAll = W.GoldButton(head, L.CHART_ALL, 110, 22, function() selected = nil; refresh() end)
  showAll:SetPoint("RIGHT", period, "LEFT", -8, 0)
  local chartTitle = W.Label(head, "", "GameFontHighlight", "text")
  chartTitle:SetPoint("LEFT", 2, 0)
  chartTitle:SetPoint("RIGHT", showAll, "LEFT", -8, 0)
  chartTitle:SetJustifyH("LEFT")
  chartTitle:SetWordWrap(false)
  local chart = W.Chart(page, { trim = true, emptyText = L.CHART_EMPTY, formatValue = function(v)
    v = math.floor(v + 0.5)
    return (v < 0 and "-" or "") .. W.FormatMoney(math.abs(v), true)
  end })
  chart:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -4)
  chart:SetPoint("RIGHT", page, "RIGHT", 0, 0)
  chart:SetHeight(110)
  local function layoutTable(withChart)
    tbl:ClearAllPoints()
    tbl:SetPoint("TOPLEFT", withChart and chart or row, "BOTTOMLEFT", 0, -8)
    tbl:SetPoint("BOTTOMRIGHT", 0, 0)
  end
  layoutTable(db.ui.chart.show)
  UI_List.table = tbl

  local function cell(e, key)
    if key == "profit" or key == "perday" then
      if not ns.Prices.Available() then return W.Colored("dim", "-") end
      local p = e.profit
      if not p then return "" end
      if p.skillUp then return W.Colored("dim", L.SKILL_UP) end
      if not p.best then return ns.Prices.Text(nil) end
      return key == "profit" and ns.Prices.Text(p.best.profit) or ns.Prices.Text(p.best.perDay)
    elseif key == "at" then return (e.ready or e.unknown) and "" or UI_List.Clock(e.expiresAt)
    end
    return ""   -- namnet och stapeln ritas av fillRow
  end
  local function value(e, key)
    local v
    if key == "char" then v = e.char.name:lower()
    elseif key == "profit" then v = e.profit and e.profit.best and e.profit.best.profit or -1e12
    elseif key == "perday" then v = e.profit and e.profit.best and e.profit.best.perDay or -1e12
    else v = e.unknown and 1e12 or e.remaining end
    if db.ui.groupByAccount then
      if type(v) == "number" then v = ("%015.0f"):format(v) end
      return ns.AccountLabel(e.char.account):lower() .. "\001" .. v
    end
    return v
  end

  local api = {}
  function api.Refresh()
    playerKey = ns.Scanner.PlayerKey()
    -- korten räknar på alla cooldowns; "Ready only" gäller bara listan
    local all = Store.Entries(db, ns.COOLDOWNS, ns.Now(), { showShort = db.settings.showShort, hidden = db.hidden })
    local entries = {}
    for _, e in ipairs(all) do
      e.id = e.key .. "|" .. e.cdKey
      e.profit = ns.Prices.ForEntry(e, e.key == playerKey)
      if e.ready or not db.settings.readyOnly then entries[#entries + 1] = e end
    end
    local s = UI_List.Summary(all)
    api.summary = s
    local priced = ns.Prices.Available() and s.priced > 0
    local dash = W.Colored("dim", "-")
    cards.ready.value:SetText(W.Colored(s.ready > 0 and "good" or "dim", L.SUM_COUNT:format(s.ready, s.total))
      .. (priced and s.readyProfit > 0 and ("   " .. ns.Prices.Text(s.readyProfit)) or ""))
    cards.perDay.value:SetText(priced and ns.Prices.Text(s.perDay) or dash)
    cards.perWeek.value:SetText(priced and ns.Prices.Text(s.perDay * 7) or dash)
    cards.next.value:SetText(s.next and (W.Colored("warn", Store.FormatRemaining(s.next.remaining) or "")
      .. W.Colored("dim", "  " .. s.next.char.name)) or dash)
    cards.best.value:SetText(s.best and (ns.Prices.Text(s.best.profit.best.perDay)
      .. W.Colored("dim", "  " .. (s.best.profit.best.name or s.best.def.name))) or dash)
    tbl:Render(entries, nil, cell, value, L.NO_DATA)
    -- diagrammet
    local ch = db.ui.chart
    head:SetShown(ch.show); chart:SetShown(ch.show)
    layoutTable(ch.show)
    api.selected = selected
    if ch.show then
      local now = ns.Now()
      local from = ns.PriceLog.PeriodStart(root.db, ch.period, now)
      local series
      if selected then
        local rs = ns.PriceLog.RecipeSeries(root.db, selected.spellID, from, now)
        series = {
          { label = L.CHART_PROFIT, color = "good", points = rs.profit },
          { label = L.CHART_SELL, color = "title", points = rs.sell },
          { label = L.CHART_COST, color = "bad", points = rs.cost },
        }
        chartTitle:SetText(selected.name .. "   " .. W.Colored("good", L.CHART_PROFIT) .. "  "
          .. W.Colored("title", L.CHART_SELL) .. "  " .. W.Colored("bad", L.CHART_COST))
      else
        series = { { label = L.SUM_perDay, color = "good",
          points = ns.PriceLog.TotalSeries(root.db, UI_List.Groups(all, playerKey), from, now) } }
        chartTitle:SetText(L.CHART_TOTAL)
      end
      showAll:SetShown(selected ~= nil)
      api.series = series
      chart:SetData(series, from, now)
      period:SetValue(ch.period)
    end
    graph:SetValue(ch.show)
    group:SetShown(select(2, ns.Counts()) > 1)
    readyOnly:SetValue(db.settings.readyOnly); short:SetValue(db.settings.showShort); group:SetValue(db.ui.groupByAccount)
  end
  api.OnShow = api.Refresh
  refresh = api.Refresh
  api.table, api.cards, api.chart, api.chartTitle, api.period = tbl, cards, chart, chartTitle, period
  function api.Select(r) selected = r; api.Refresh() end
  api.Refresh()
  return api
end
