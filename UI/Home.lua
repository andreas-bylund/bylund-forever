local ADDON, ns = ...
-- Sidan "Home": det som är värt att göra just nu, på alla karaktärer, och guldet i korthet.
--   Vänster: rubriken "N things worth doing" och en rad per sak (klick öppnar sidan som hör till), sedan "Coming up"
--            med de närmaste cooldowns och rested-taken, och "Raid lockouts" med vilka som är låsta till vilken raid.
--   Höger:   guldet på alla karaktärer, ändringen på 30 dagar med en liten kurva, och vad föremålen är värda.
-- UI_Home.Todo och UI_Home.Soon är rena funktioner av databasen, så de går att testa utan fönster.
-- Dolda karaktärer och avstängda sidor (Settings) är inte med.
local W, L, Snap = ns.W, ns.L, ns.Snap
local UI_Home = {}
ns.UI_Home = UI_Home

UI_Home.ICONS = { mail = "Interface\\Icons\\INV_Letter_15", rested = "Interface\\Icons\\Spell_Nature_Sleep",
  study = "Interface\\Icons\\INV_Misc_Book_09", lock = "Interface\\Icons\\INV_Misc_Key_04" }
UI_Home.SOON, UI_Home.LOCKS, UI_Home.FEW = 6, 6, 3     -- högst så många rader; FEW när det är trångt
local ROW_H, RIGHT_W, PERIOD = 50, 236, 30 * 86400
local LINE_H, HEAD_H, GAP = 24, 32, 12     -- rutorna "Coming up" och "Raid lockouts"

local function money(v) return W.FormatMoney(v, true) end

-- Namnet i klassens färg.
local function who(key, class)
  if not class then
    local ch = Snap.Get(ns.db, "char", key)
    class = ch and ch.class
  end
  return ns.UI_Characters.ClassColor(class) .. key .. "|r"
end

local function cooldowns(db, now, readyOnly)
  if not ns.UI.TabOn("cooldowns") then return {} end
  return ns.CD.Store.Entries(ns.CD.db, ns.CD.COOLDOWNS, now, { readyOnly = readyOnly, hidden = db.hidden,
    showShort = db.cd.settings.showShort })
end
local function rested(db, now)
  if not ns.UI.TabOn("rested") then return {} end
  return ns.RS.Store.Entries(ns.RS.db, now, { hidden = db.hidden, hideMaxed = true })
end

-- Antal cooldowns som är klara (siffran i menyn).
function UI_Home.ReadyCount(db, now) return #cooldowns(db, now, true) end

-- Cooldownens rad: det bästa receptet när det går att veta vilket karaktären kan, annars gruppens namn.
local function cooldownRow(e)
  local prices = ns.CD.Prices.ForEntry(e, e.key == ns.PlayerKey())
  local best = prices and not prices.guess and prices.best or nil
  local name, item = e.def.name, e.def.item
  for _, s in ipairs(e.def.spells) do
    if best and s[1] == best.spellID then name, item = s[2], s[4] or item end
  end
  item = item or e.def.spells[1][4]
  local study = e.def.essences ~= nil
  local detail, profit
  if study and ((prices and prices.skillUp) or (e.cd and e.cd.maxed == false)) then
    detail = L.HOME_STUDY_SKILL
  elseif best and best.profit then
    profit = best.profit
    detail = profit <= 0 and L.HOME_NO_PROFIT or (study and L.HOME_STUDY_WORTH or L.HOME_PROFIT):format(money(profit))
  end
  return { kind = "cooldown", title = L.HOME_READY:format(name), who = who(e.key, e.char.class), detail = detail,
    profit = profit, icon = study and UI_Home.ICONS.study or W.ItemIcon(item), page = "cooldowns" }
end

-- Allt som är värt att göra: brev som går ut (snarast först), cooldowns (mest vinst först), fullt utvilade.
function UI_Home.Todo(db, now)
  local out = {}
  for _, m in ipairs(ns.Inventory.Expiring(db, now)) do
    local rec, n = Snap.Get(db, "inv_mail", m.key), 0
    for _, it in pairs(rec and rec.items or {}) do n = n + (it.n or 0) + (it.b or 0) end
    local left = m.exp - now
    if left > -86400 then   -- för länge sedan: brevet är borta, inget att göra
      out[#out + 1] = { kind = "mail", title = L.HOME_MAIL, who = who(m.key), icon = UI_Home.ICONS.mail, page = "items", loc = "mail",
        detail = left <= 0 and L.HOME_MAIL_GONE:format(ns.Plural(n, L.HOME_ITEM, L.HOME_ITEMS_N)) or L.HOME_MAIL_LEFT:format(ns.Plural(n, L.HOME_ITEM, L.HOME_ITEMS_N), ns.Store.FormatRemaining(left) or "?") }
    end
  end
  local list = {}
  for i, e in ipairs(cooldowns(db, now, true)) do
    list[i] = cooldownRow(e)
    list[i].order = i
  end
  table.sort(list, function(a, b)
    -- okänd vinst sorteras som 0: efter det som ger guld, före det som går back
    local pa, pb = a.profit or 0, b.profit or 0
    if pa ~= pb then return pa > pb end
    return a.order < b.order
  end)
  for _, r in ipairs(list) do out[#out + 1] = r end
  local full = {}
  for _, e in ipairs(rested(db, now)) do if e.full then full[#full + 1] = e end end
  if #full > 2 then   -- många utvilade blir en rad, annars tränger de undan resten
    local names = {}
    for i = 1, 3 do names[i] = who(full[i].key, full[i].char.class) end
    out[#out + 1] = { kind = "rested", title = L.HOME_RESTED_N:format(#full), who = table.concat(names, ", "),
      detail = #full > 3 and L.HOME_AND_MORE:format(#full - 3) or nil, icon = UI_Home.ICONS.rested, page = "rested" }
  else
    for _, e in ipairs(full) do
      out[#out + 1] = { kind = "rested", title = L.HOME_RESTED, who = who(e.key, e.char.class),
        detail = L.HOME_RESTED_SUB:format(tostring(e.char.level)), icon = UI_Home.ICONS.rested, page = "rested" }
    end
  end
  return out
end

-- Det som händer härnäst: { remaining, title, who, icon, page }, snarast först, högst UI_Home.SOON.
function UI_Home.Soon(db, now)
  local all, out = {}, {}
  for _, e in ipairs(cooldowns(db, now)) do
    if not e.ready and not e.unknown then
      all[#all + 1] = { remaining = e.remaining, title = e.def.name, who = who(e.key, e.char.class), page = "cooldowns",
        icon = e.def.essences and UI_Home.ICONS.study or W.ItemIcon(e.def.item or e.def.spells[1][4]) }
    end
  end
  for _, e in ipairs(rested(db, now)) do
    if not e.full and e.remaining < math.huge then
      all[#all + 1] = { remaining = e.remaining, title = L.HOME_RESTED, who = who(e.key, e.char.class), page = "rested",
        icon = UI_Home.ICONS.rested }
    end
  end
  table.sort(all, function(a, b)
    if a.remaining ~= b.remaining then return a.remaining < b.remaining end
    return a.title .. a.who < b.title .. b.who
  end)
  for i = 1, math.min(UI_Home.SOON, #all) do out[i] = all[i] end
  return out
end

-- "Getting started": { key, done, page } per steg, och om listan är klar. De fyra första läsningarna och Auctionator
-- krävs; fler karaktärer och konton är frivilligt och håller den inte kvar.
function UI_Home.Guide(db)
  local chars, accounts = ns.Counts()
  local function read(loc) return next(Snap.All(db, "inv_" .. loc)) ~= nil end
  local recipes, crafts = ns.Recipes.AnyRead(db)
  local steps = {
    { key = "chars", done = chars > 1, optional = true, n = chars },
    { key = "bank", done = read("bank") }, { key = "mail", done = read("mail") }, { key = "ah", done = read("ah") },
    { key = "profs", done = recipes, optional = not crafts, page = ns.UI.TabOn("recipes") and "recipes" or nil },
    { key = "prices", done = ns.Prices.HasAuctionator() },
    { key = "accounts", done = accounts > 1, optional = true, page = "sync" },
  }
  local finished = true
  for _, s in ipairs(steps) do if not s.done and not s.optional then finished = false end end
  return steps, finished
end

function UI_Home.Model(db, now)
  local m = { todo = UI_Home.Todo(db, now), soon = UI_Home.Soon(db, now), from = now - PERIOD, to = now }
  local steps, finished = UI_Home.Guide(db)
  if not finished and not db.guide.hidden then
    m.guide = {}   -- när det finns annat att göra tar bara stegen som är kvar plats
    for _, s in ipairs(steps) do if #m.todo == 0 or not s.done then m.guide[#m.guide + 1] = s end end
  end
  m.locks, m.lockInfo = ns.Lockouts.Raids(db, now, ns.RS.Scanner.MaxLevel())
  -- guldet är inte känt längre tillbaka än den första avläsningen
  local first = ns.Gold.PeriodStart(db, nil, "all", now)
  if first > m.from then m.from, m.since = first, first end
  m.gold, m.count = ns.Gold.Total(db)
  m.points = ns.Gold.Series(db, nil, m.from, now)
  local s = ns.Gold.Stats(m.points)
  m.change = s and s.change
  if ns.UI.TabOn("items") then m.items = ns.Inventory.Value(db) end
  return m
end

-- En textlänk: rubrikfärg, understruken under musen.
local function link(parent, text, onClick)
  local b = CreateFrame("Button", nil, parent)
  b:SetHeight(18)
  b.text = W.Label(b, text, "GameFontHighlight", "title")
  b.text:SetPoint("LEFT")
  b.line = W.GoldLine(b, 0.8)
  b.line:SetPoint("TOPLEFT", b.text, "BOTTOMLEFT", 0, -1); b.line:SetPoint("TOPRIGHT", b.text, "BOTTOMRIGHT", 0, -1)
  b.line:Hide()
  b:SetScript("OnEnter", function(self) self.line:Show() end)
  b:SetScript("OnLeave", function(self) self.line:Hide() end)
  b:SetScript("OnClick", onClick)
  return b
end

-- En ruta med rubrik och korta rader (ikon, titel, vem, två texter till höger). onClick(entry), tip(entry, tooltip).
local function box(parent, title, max, onClick, tip)
  local b = W.Panel(parent, "right")
  b.head = W.Label(b, title, "GameFontNormal", "text")
  b.head:SetPoint("TOPLEFT", 12, -11)
  b.note = W.Label(b, "", "GameFontHighlightSmall", "dim", "RIGHT")
  b.note:SetPoint("TOPRIGHT", -14, -12)
  b.empty = W.Label(b, "", "GameFontHighlight", "muted")
  b.empty:SetPoint("TOPLEFT", 12, -HEAD_H - 4); b.empty:SetPoint("RIGHT", -12, 0)
  b.empty:SetWordWrap(false)
  b.rows = {}
  for i = 1, max do
    local r = CreateFrame("Button", nil, b)
    r:SetHeight(LINE_H)
    r:SetPoint("TOPLEFT", 4, -HEAD_H - (i - 1) * LINE_H); r:SetPoint("TOPRIGHT", -4, -HEAD_H - (i - 1) * LINE_H)
    r:SetHighlightTexture(W.HIGHLIGHT, "ADD")
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(16, 16); r.icon:SetPoint("LEFT", 9, 0)
    r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    r.title = W.Label(r, "", "GameFontHighlight", "text")
    r.title:SetPoint("LEFT", 33, 0); r.title:SetWidth(150); r.title:SetWordWrap(false)
    r.when = W.Label(r, "", "GameFontHighlight", "warn", "RIGHT")
    r.when:SetPoint("RIGHT", -10, 0); r.when:SetWidth(66); r.when:SetWordWrap(false)
    r.extra = W.Label(r, "", "GameFontHighlight", "muted", "RIGHT")
    r.extra:SetPoint("RIGHT", r.when, "LEFT", -8, 0); r.extra:SetWidth(70); r.extra:SetWordWrap(false)
    r.who = W.Label(r, "", "GameFontHighlight", "text")
    r.who:SetPoint("LEFT", 190, 0); r.who:SetPoint("RIGHT", r.extra, "LEFT", -8, 0); r.who:SetWordWrap(false)
    r:SetScript("OnClick", function(self) if self.entry and onClick then onClick(self.entry) end end)
    r:SetScript("OnEnter", function(self)
      if not (self.entry and tip) then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      tip(self.entry, GameTooltip)
      GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    b.rows[i] = r
  end
  -- n rader syns; 0 rader visar b.empty på en egen rad
  function b:SetLines(n)
    self.lines = n
    self:SetHeight(HEAD_H + math.max(1, n) * LINE_H + 8)
    for i, r in ipairs(self.rows) do r:SetShown(i <= n and r.entry ~= nil) end
  end
  return b
end
local function boxHeight(n) return HEAD_H + math.max(1, n) * LINE_H + 8 end
UI_Home.Box, UI_Home.BoxHeight, UI_Home.LINE_H = box, boxHeight, LINE_H     -- sidan för en karaktär har samma rutor

-- "Bylund Druid 8/10, Bylund Mage 3/10"
local function savedText(r)
  local parts = {}
  for i, s in ipairs(r.saved) do
    local p = ns.Lockouts.Progress(s.lock)
    parts[i] = who(s.key) .. (p and W.Colored("dim", " " .. p) or "")
  end
  return table.concat(parts, ", ")
end

function UI_Home.Build(page)
  local api = {}
  local head = W.Label(page, "", "GameFontNormalLarge", "title")
  head:SetPoint("TOPLEFT", 2, -6)
  W.Shadow(head)

  -- höger: guldet och föremålen
  local card = W.Panel(page, "right")
  card:SetPoint("TOPRIGHT", 0, 0)
  card:SetSize(RIGHT_W, 176)
  local goldHead = W.Label(card, L.HOME_GOLD, "GameFontHighlightSmall", "muted")
  goldHead:SetPoint("TOPLEFT", 14, -12)
  local gold = W.Label(card, "", "GameFontNormalLarge", "title")
  gold:SetPoint("TOPLEFT", goldHead, "BOTTOMLEFT", 0, -6)
  local change = W.Label(card, "", "GameFontHighlight", "text")
  change:SetPoint("TOPLEFT", gold, "BOTTOMLEFT", 0, -4)
  local chart = W.Chart(card, { mini = true, formatValue = money })
  chart:SetPoint("TOPLEFT", 12, -72); chart:SetPoint("BOTTOMRIGHT", -12, 34)
  local toGold = link(card, L.HOME_GOLD_LINK, function() ns.UI:ShowTab("overview") end)
  toGold:SetPoint("BOTTOMLEFT", 14, 10); toGold:SetWidth(RIGHT_W - 28)

  local items = W.Panel(page, "right")
  items:SetPoint("TOPRIGHT", card, "BOTTOMRIGHT", 0, -10)
  items:SetSize(RIGHT_W, 78)
  local itemsHead = W.Label(items, L.HOME_ITEMS, "GameFontHighlightSmall", "muted")
  itemsHead:SetPoint("TOPLEFT", 14, -12)
  local worth = W.Label(items, "", "GameFontNormalLarge", "text")
  worth:SetPoint("TOPLEFT", itemsHead, "BOTTOMLEFT", 0, -6)
  local toItems = link(items, L.HOME_ITEMS_LINK, function()
    local o = ns.db.itemsUI
    o.account, o.loc, o.sort = "all", "all", { key = "value", desc = true }
    ns.UI:ShowTab("items")
  end)
  toItems:SetPoint("BOTTOMLEFT", 14, 8); toItems:SetWidth(RIGHT_W - 28)
  items:SetShown(ns.UI.TabOn("items"))

  -- vänster: att göra
  local list = W.VirtualList(page, ROW_H, { onClick = function(e)
    if not (e.page and ns.UI.tabs and ns.UI.tabs:Has(e.page)) then return end
    if e.loc then ns.db.itemsUI.account, ns.db.itemsUI.loc = "all", e.loc end
    ns.UI:ShowTab(e.page)
  end })
  list:SetPoint("TOPLEFT", 0, -34)
  list:SetPoint("RIGHT", page, "RIGHT", -(RIGHT_W + 18), 0)
  local none = W.Label(page, "", "GameFontHighlight", "muted")
  none:SetPoint("TOPLEFT", 2, -38); none:SetPoint("RIGHT", page, "RIGHT", -(RIGHT_W + 18), 0)

  local soon = box(page, L.HOME_SOON, UI_Home.SOON, function(e)
    if ns.UI.tabs and ns.UI.tabs:Has(e.page) then ns.UI:ShowTab(e.page) end
  end)
  local guide = box(page, L.GUIDE, 7, function(s) if s.page then ns.UI:ShowTab(s.page) end end)
  for _, r in ipairs(guide.rows) do   -- texten får hela raden
    r.title:SetWidth(126)
    r.who:ClearAllPoints(); r.who:SetPoint("LEFT", 164, 0); r.who:SetPoint("RIGHT", r.when, "LEFT", -4, 0)
    r.when:SetWidth(44)
  end
  local hide = link(guide, L.GUIDE_HIDE, function() ns.db.guide.hidden = true; ns:Fire("DataChanged") end)
  hide:SetWidth(34); hide:SetPoint("TOPRIGHT", -10, -9)
  local locks = box(page, L.HOME_LOCKS, UI_Home.LOCKS, nil, function(r, tt)
    tt:AddLine(r.name .. (r.diff and (" (" .. r.diff .. ")") or ""), 1, 0.82, 0.25)
    tt:AddLine(L.HOME_LOCK_TIP_SAVED, 0.6, 0.6, 0.6)
    for _, s in ipairs(r.saved) do tt:AddDoubleLine(who(s.key), ns.Lockouts.Progress(s.lock) or "", 1, 1, 1, 1, 1, 1) end
    local function names(head, list)
      if #list == 0 then return end
      tt:AddLine(" ")
      tt:AddLine(head, 0.6, 0.6, 0.6)
      for i = 1, math.min(10, #list) do tt:AddLine(who(list[i])) end
      if #list > 10 then tt:AddLine(L.HOME_AND_MORE:format(#list - 10), 0.6, 0.6, 0.6) end
    end
    names(L.HOME_LOCK_TIP_FREE, r.free)
    names(L.HOME_LOCK_TIP_UNREAD, api.model.lockInfo.unread)
  end)

  local function fill(row, e)
    row.icon:SetTexture(e.icon)
    row.title:SetText(e.title)
    row.sub:SetText(e.who .. (e.detail and ("  -  " .. e.detail) or ""))
    row:SetBadge(ns.UI.tabs and ns.UI.tabs:Has(e.page) and ">" or "", "muted")
  end

  -- Listan är så hög som raderna kräver, men lämnar alltid plats för några rader i rutorna under. Det som blir över
  -- ger rutorna fler rader, "Coming up" först.
  local function layout(m)
    local H = (page:GetHeight() or 0) - 34
    local hasLocks = #m.locks > 0 or m.lockInfo.max > 0      -- utan någon på högsta nivån säger rutan ingenting
    local nSoon, nLocks = math.min(#m.soon, UI_Home.FEW), math.min(#m.locks, UI_Home.FEW)
    local fixed = (m.guide and boxHeight(#m.guide) + GAP or 0) + (#m.soon > 0 and boxHeight(nSoon) + GAP or 0) + (hasLocks and boxHeight(nLocks) + GAP or 0)
    local h = 24
    if #m.todo > 0 then h = math.min(#m.todo * ROW_H, math.floor(math.max(ROW_H, H - fixed) / ROW_H) * ROW_H) end
    local spare = math.floor(math.max(0, H - h - fixed) / LINE_H)
    local more = math.min(spare, math.min(#m.soon, UI_Home.SOON) - nSoon)
    nSoon, spare = nSoon + more, spare - more
    nLocks = nLocks + math.min(spare, math.min(#m.locks, UI_Home.LOCKS) - nLocks)
    list:SetHeight(h)
    local y = -34 - h - GAP
    guide:SetShown(m.guide ~= nil); soon:SetShown(#m.soon > 0); locks:SetShown(hasLocks)
    for _, b in ipairs({ { guide, m.guide and #m.guide or 0 }, { soon, nSoon }, { locks, nLocks } }) do
      -- får rutan inte plats under guiden i ett litet fönster visas den inte
      if b[1] ~= guide and m.guide and -y + boxHeight(b[2]) > H + 34 then b[1]:Hide() end
      if b[1]:IsShown() then
        b[1]:SetLines(b[2])
        b[1]:ClearAllPoints()
        b[1]:SetPoint("TOPLEFT", page, "TOPLEFT", 0, y); b[1]:SetPoint("RIGHT", list, "RIGHT", 0, 0)
        y = y - boxHeight(b[2]) - GAP
      end
    end
  end

  function api.Refresh()
    local db = ns.db
    local m = UI_Home.Model(db, ns.Now())
    api.model = m
    local n = #m.todo
    head:SetText(n == 0 and m.guide and L.HOME_WELCOME or n == 0 and L.HOME_NONE or n == 1 and L.HOME_ONE or L.HOME_N:format(n))
    none:SetShown(n == 0)
    none:SetText(m.guide and L.HOME_WELCOME_SUB or m.count == 0 and L.HOME_NEW or L.HOME_NONE_SUB)
    list:SetShown(n > 0)
    for i, r in ipairs(guide.rows) do
      local s = m.guide and m.guide[i]
      r.entry = s
      if s then
        r.icon:SetTexture(s.done and "Interface\\RaidFrame\\ReadyCheck-Ready" or "Interface\\RaidFrame\\ReadyCheck-Waiting")
        r.title:SetText(L["GUIDE_" .. s.key])
        r.who:SetText(W.Colored(s.done and "dim" or "text", L["GUIDE_" .. s.key .. "_TEXT"]:format(s.n)))
        r.when:SetText(s.done and W.Colored("good", L.GUIDE_DONE) or s.page and W.Colored("muted", ">") or "")
      end
    end
    for i, r in ipairs(soon.rows) do
      local e = m.soon[i]
      r.entry = e
      if e then
        r.icon:SetTexture(e.icon)
        r.title:SetText(e.title); r.who:SetText(e.who)
        r.when:SetText(ns.Store.FormatRemaining(e.remaining) or "")
      end
    end
    for i, r in ipairs(locks.rows) do
      local e = m.locks[i]
      r.entry = e
      if e then
        r.icon:SetTexture(UI_Home.ICONS.lock)
        r.title:SetText(e.name); r.who:SetText(savedText(e))
        r.extra:SetText(#e.free > 0 and W.Colored("good", L.HOME_LOCK_FREE:format(#e.free))
          or m.lockInfo.read > 1 and L.HOME_LOCK_ALL or "")
        r.when:SetText(W.Colored("muted", ns.Store.FormatRemaining(e.exp - ns.Now()) or ""))
      end
    end
    local info = m.lockInfo
    locks.empty:SetText(#m.locks > 0 and "" or info.read > 0 and L.HOME_LOCK_NONE or L.HOME_LOCK_UNREAD)
    locks.note:SetText(info.read > 0 and #info.unread > 0
      and L.HOME_LOCK_MISSING:format(ns.Plural(#info.unread, L.CHARACTER, L.CHARACTERS)) or "")
    layout(m)
    list:Render(m.todo, fill)
    gold:SetText(m.count > 0 and money(m.gold) or "-")
    local c = m.change or 0
    change:SetText(m.count == 0 and "" or c == 0 and W.Colored("muted", L.HOME_SAME)
      or W.Colored(c > 0 and "good" or "bad", m.since and L.HOME_CHANGE_SINCE:format((c > 0 and "+" or "") .. money(c), date and date("%d %b", m.since) or "?")
        or L.HOME_CHANGE:format((c > 0 and "+" or "") .. money(c))))
    chart:SetData({ { label = L.OV_GOLD, color = "title", points = m.points } }, m.from, m.to)
    worth:SetText(m.items and m.items > 0 and money(m.items) or "-")
  end
  page:SetScript("OnSizeChanged", function() if api.model then layout(api.model) end end)
  api.OnShow = api.Refresh
  api.head, api.none, api.list, api.soon, api.locks, api.gold, api.change, api.chart = head, none, list, soon, locks, gold, change, chart
  api.guide, api.guideHide = guide, hide
  api.worth, api.itemsPanel, api.links = worth, items, { gold = toGold, items = toItems }
  api.Refresh()
  return api
end
