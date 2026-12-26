local ADDON, ns = ...
-- Sidan "Characters: Everyone": en rad per karaktär på alla konton: klass och konto, nivå, rested, nästa cooldown, guld,
-- värdet av föremålen och när den senast spelades. Klick på en rubrik sorterar, klick på en rad öppnar karaktärens sida
-- (UI\Character.lua), högerklick ger en meny: dölj/visa, guldet över tid, glöm karaktären (Forget.lua). Dolda karaktärer visas bara när knappen uppe till höger är på.
local W, L, Store = ns.W, ns.L, ns.Store
local UI_Characters = {}
ns.UI_Characters = UI_Characters

function UI_Characters.ClassColor(class)
  local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
  if c and c.colorStr then return "|c" .. c.colorStr end
  return "|cffffffff"
end

local CLASS_ICON = {
  WARRIOR = "ClassIcon_Warrior", PALADIN = "ClassIcon_Paladin", HUNTER = "ClassIcon_Hunter", ROGUE = "ClassIcon_Rogue",
  PRIEST = "ClassIcon_Priest", SHAMAN = "ClassIcon_Shaman", MAGE = "ClassIcon_Mage", WARLOCK = "ClassIcon_Warlock",
  DRUID = "ClassIcon_Druid",
}
function UI_Characters.ClassIcon(class)
  return "Interface\\Icons\\" .. (CLASS_ICON[class or ""] or "INV_Misc_QuestionMark")
end

-- "Mage" på spelets språk.
function UI_Characters.ClassName(class)
  if not class then return "?" end
  local names = LOCALIZED_CLASS_NAMES_MALE
  return names and names[class] or (class:sub(1, 1) .. class:sub(2):lower())
end

-- När karaktären senast spelades: den nyaste av dess bilder. "char" ensam räcker inte, den skrivs bara när något
-- ändras (ny nivå), men väskor, guld och rested läses varje gång.
function UI_Characters.LastSeen(db, key)
  local last = 0
  for _, set in pairs(db.snap or {}) do
    local rec = set[key]
    local t = type(rec) == "table" and tonumber(rec.t or rec.updatedAt) or 0
    if t > last then last = t end
  end
  return last
end

-- En post per karaktär: { key, id, char, me, hidden, seen, level, gold, items, rested = post ur Rested, cd = nästa
-- cooldown, ready = antal klara }. Andra värdet är antalet dolda. opts.hidden = true tar med dem.
function UI_Characters.Entries(db, now, opts)
  local me, out, hidden = ns.PlayerKey(), {}, 0
  local rested, cds, ready = {}, {}, {}
  if ns.UI.TabOn("rested") then
    for _, e in ipairs(ns.RS.Store.Entries(ns.RS.db, now)) do rested[e.key] = e end
  end
  if ns.UI.TabOn("cooldowns") then
    for _, e in ipairs(ns.CD.Store.Entries(ns.CD.db, ns.CD.COOLDOWNS, now, { showShort = db.cd.settings.showShort })) do
      if not e.unknown then
        cds[e.key] = cds[e.key] or e
        if e.ready then ready[e.key] = (ready[e.key] or 0) + 1 end
      end
    end
  end
  for _, e in ipairs(Store.Chars(db)) do
    e.hidden = db.hidden[e.key] == true
    if e.hidden then hidden = hidden + 1 end
    if not e.hidden or (opts and opts.hidden) then
      e.me = e.key == me
      e.seen = e.me and now or UI_Characters.LastSeen(db, e.key)
      e.level = tonumber(e.char.level)
      e.gold = ns.Gold.Of(db, e.key)
      e.items = ns.Inventory.Value(db, { key = e.key })
      e.rested, e.cd, e.ready = rested[e.key], cds[e.key], ready[e.key] or 0
      out[#out + 1] = e
    end
  end
  return out, hidden
end

-- ---------------------------------------------------------------- raden som Everyone, Rested XP och Leveling delar
UI_Characters.ROW_H = 40

-- Klick på en rad: vänster öppnar karaktärens sida, höger ger menyn.
function UI_Characters.OnClick(e, button, row)
  if button == "RightButton" then UI_Characters.ShowMenu(e, row) else ns.UI_Character.Open(e.key) end
end

function UI_Characters.ShowGold(key)
  local ch = ns.Snap.Get(ns.db, "char", key)
  ns.db.overview.account, ns.db.overview.char = ch and ch.account or "all", key
  ns.UI:ShowTab("overview")
end

-- Menyn för en karaktär. e behöver bara key; open = den öppnas från karaktärens egen sida.
function UI_Characters.ShowMenu(e, row, open)
  local db = ns.db
  local items = { { text = e.key, header = true } }
  if not open then items[2] = { text = L.MENU_OPEN, onClick = function() ns.UI_Character.Open(e.key) end } end
  if db.hidden[e.key] then
    items[#items + 1] = { text = L.MENU_SHOW, onClick = function() db.hidden[e.key] = nil; ns:Fire("DataChanged") end }
  else
    items[#items + 1] = { text = L.MENU_HIDE, onClick = function() db.hidden[e.key] = true; ns:Fire("DataChanged") end }
  end
  if ns.Gold.Of(db, e.key) then
    items[#items + 1] = { text = L.MENU_GOLD, onClick = function() UI_Characters.ShowGold(e.key) end }
  end
  if e.key ~= ns.PlayerKey() then
    items[#items + 1] = { text = L.MENU_FORGET, role = "bad", onClick = function()
      W.Confirm(L.CONFIRM_FORGET:format(e.key), function() ns.Forget.Character(e.key) end)
    end }
  end
  W.ShowPopup(row, items, 220)
end

-- Klassikon, namn i klassens färg och en dämpad rad under. create ges till W.Table som onRow, fill körs från fillRow.
function UI_Characters.CreateRow(r)
  r.icon = r:CreateTexture(nil, "ARTWORK")
  r.icon:SetSize(26, 26)
  r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  r.title = W.Label(r, "", "GameFontNormal", "text")
  r.title:SetWordWrap(false)
  r.sub = W.Label(r, "", "GameFontHighlightSmall", "dim")
  r.sub:SetWordWrap(false)
end
function UI_Characters.FillRow(r, x, w, key, char)
  r.icon:ClearAllPoints(); r.icon:SetPoint("LEFT", r, "LEFT", x + 7, 0)
  r.icon:SetTexture(UI_Characters.ClassIcon(char.class))
  r.title:ClearAllPoints(); r.title:SetPoint("LEFT", r, "LEFT", x + 42, 7); r.title:SetWidth(w - 44)
  r.sub:ClearAllPoints(); r.sub:SetPoint("LEFT", r, "LEFT", x + 42, -8); r.sub:SetWidth(w - 44)
  r.title:SetText(UI_Characters.ClassColor(char.class) .. key .. "|r")
  local sub = UI_Characters.ClassName(char.class)
  if select(2, ns.Counts()) > 1 then sub = sub .. "  |  " .. ns.AccountLabel(char.account) end
  local hidden = ns.db.hidden[key] == true
  if hidden then sub = sub .. "  |  " .. L.BADGE_HIDDEN end
  r.sub:SetText(sub)
  r:SetAlpha(hidden and 0.6 or 1)
end

-- En stapel i kolumnen `column`: text till vänster och höger ovanför, stapeln under. value = nil visar bara texten.
function UI_Characters.FillMeter(r, tbl, column, value, left, right, role)
  local x, w = tbl:Column(column)
  local m = r.meter
  if not m then
    m = { bar = ns.UI_Leveling.Bar(r, 5), left = W.Label(r, "", "GameFontHighlight", "text"),
      right = W.Label(r, "", "GameFontHighlightSmall", "dim", "RIGHT") }
    r.meter = m
  end
  x, w = x + 14, w - 14
  m.left:ClearAllPoints(); m.left:SetPoint("LEFT", r, "LEFT", x, value and 6 or 0)
  m.right:ClearAllPoints(); m.right:SetPoint("RIGHT", r, "LEFT", x + w, value and 6 or 0)
  m.left:SetText(left or ""); m.right:SetText(right or "")
  m.bar:SetShown(value ~= nil)
  if value then
    m.bar:ClearAllPoints(); m.bar:SetPoint("LEFT", r, "LEFT", x, -9); m.bar:SetWidth(w)
    local c = W.ThemeColor(role or "title")
    m.bar:SetColor(c[1], c[2], c[3])
    m.bar:SetValue(value)
  end
end

local function columns()
  local out = { { key = "name", label = L.CH_NAME, w = 0 }, { key = "level", label = L.CH_LEVEL, w = 54, align = "RIGHT", defaultDesc = true } }
  if ns.UI.TabOn("rested") then out[#out + 1] = { key = "rested", label = L.PAGE_RESTED, w = 92, align = "RIGHT", defaultDesc = true } end
  if ns.UI.TabOn("cooldowns") then out[#out + 1] = { key = "cd", label = L.CH_COOLDOWN, w = 176, align = "RIGHT" } end
  out[#out + 1] = { key = "gold", label = L.NAV_GOLD, w = 84, align = "RIGHT", defaultDesc = true }
  out[#out + 1] = { key = "items", label = L.NAV_ITEMS, w = 84, align = "RIGHT", defaultDesc = true }
  out[#out + 1] = { key = "seen", label = L.CH_SEEN, w = 104, align = "RIGHT", defaultDesc = true }
  return out
end

local function money(v) return W.FormatMoney(v, true) end
local NONE = "-"
local function cell(e, key)
  local dim = function(text) return W.Colored("dim", text) end
  if key == "level" then return e.level and tostring(e.level) or dim("?")
  elseif key == "rested" then
    local r = e.rested
    if not r then return dim(NONE) end
    if r.maxed then return dim(L.CH_MAX) end
    if r.full then return W.Colored("good", L.CH_FULL) end
    return ns.RS.Store.Percent(r.est.share)
  elseif key == "cd" then
    if e.ready > 1 then return W.Colored("good", L.CH_READY_N:format(e.ready)) end
    if not e.cd then return dim(NONE) end
    if e.cd.ready then return W.Colored("good", L.CH_READY:format(e.cd.def.name)) end
    return e.cd.def.name .. "  " .. dim(Store.FormatRemaining(e.cd.remaining) or "")
  elseif key == "gold" then return e.gold and money(e.gold) or dim(NONE)
  elseif key == "items" then return e.items > 0 and money(e.items) or dim(NONE)
  elseif key == "seen" then
    if e.me then return W.Colored("good", L.CH_NOW) end
    return e.seen > 0 and dim(L.CH_AGO:format(W.Ago(e.seen, ns.Now()))) or dim(NONE)
  end
  return ""   -- namnet ritas av fillRow
end
local function value(e, key)
  if key == "name" then return e.key:lower()
  elseif key == "rested" then return e.rested and e.rested.est and e.rested.est.share or nil
  elseif key == "cd" then return e.cd and e.cd.remaining or nil end
  return e[key]
end

function UI_Characters.Build(page)
  local db = ns.db
  local o = db.charactersUI
  local total = W.Label(page, "", "GameFontHighlight", "text")
  total:SetPoint("TOPLEFT", 4, -5)
  local toggle = W.GoldButton(page, "", 170, 22, function()
    db.charactersUI.showHidden = not db.charactersUI.showHidden
    ns:Fire("DataChanged")
  end)
  toggle:SetPoint("TOPRIGHT", 0, 0)
  local tbl = W.Table(page, columns(), { sort = o.sort, noTitle = true, rowH = UI_Characters.ROW_H, headH = 22, font = "GameFontHighlight",
    rowTip = L.CH_TIP,
    rankFn = function(e) return e.hidden and 1 or 0 end,     -- dolda alltid sist
    onClick = UI_Characters.OnClick,
    tooltipFn = function(e, tt)
      tt:AddLine(e.key, 1, 0.82, 0.25)
      local change = e.gold and ns.Gold.Change(db, e.key, 7 * 86400, ns.Now()) or 0
      if change ~= 0 then tt:AddLine(L.CH_CHANGE:format((change > 0 and "+" or "") .. money(change)), 0.9, 0.9, 0.9) end
      if e.cd and not e.cd.ready then tt:AddLine(L.CH_CD_TIP:format(e.cd.def.name, Store.FormatRemaining(e.cd.remaining) or "?"), 0.9, 0.9, 0.9) end
      if e.rested and e.rested.est and not e.rested.full and e.rested.remaining < math.huge then
        tt:AddLine(L.CH_RESTED_TIP:format(Store.FormatRemaining(e.rested.remaining) or "?"), 0.9, 0.9, 0.9)
      end
      for _, l in ipairs(ns.Lockouts.Of(db, e.key, ns.Now()) or {}) do
        local progress = ns.Lockouts.Progress(l)
        tt:AddLine(L.CH_LOCK_TIP:format(l.name .. (progress and (" " .. progress) or ""), Store.FormatRemaining(l.exp - ns.Now()) or "?"), 0.9, 0.9, 0.9)
      end
    end,
    onRow = UI_Characters.CreateRow,
    fillRow = function(r, e, x, w) UI_Characters.FillRow(r, x, w, e.key, e.char) end })
  tbl:SetPoint("TOPLEFT", 0, -28)
  tbl:SetPoint("BOTTOMRIGHT", 0, 0)

  local api = {}
  function api.Refresh()
    db = ns.db
    o = db.charactersUI
    tbl.sort = o.sort
    local entries, hidden = UI_Characters.Entries(db, ns.Now(), { hidden = o.showHidden })
    tbl:Render(entries, nil, cell, value, hidden > 0 and L.CH_ALL_HIDDEN or L.CHARS_EMPTY)
    toggle:SetShown(hidden > 0)
    toggle:SetText((o.showHidden and L.CH_HIDE_N or L.CH_SHOW_N):format(hidden))
    local sum, n = ns.Gold.Total(db)
    local worth = ns.Inventory.Value(db)
    total:SetText(n > 0 and (L.CHARS_TOTAL:format(W.FormatMoney(sum), ns.Plural(n, L.CHARACTER, L.CHARACTERS))
      .. (worth > 0 and ("   |   " .. L.CHARS_TOTAL_ITEMS:format(money(worth))) or "")) or "")
  end
  api.OnShow = api.Refresh
  api.table, api.total, api.toggle = tbl, total, toggle
  api.Refresh()
  return api
end
