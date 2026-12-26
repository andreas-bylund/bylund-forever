local ADDON, ns = ...
-- Sidan för en karaktär (nyckeln character): allt som är känt om den på ett ställe. Den har inget eget namn i raden
-- överst utan öppnas från listorna (UI_Character.Open), och "Back" går till sidan man kom ifrån.
--   Överst: klassikon, namn, klass, konto och senast spelad; väljare för en annan karaktär, More (menyn) och Back.
--   Kort:   guld, föremålens värde, level och rested. Klick öppnar sidan som hör till.
--   Vänster: det den har på sig (Gear.lua), eller alla dess föremål, mest värt först; namnen ovanför väljer (db.characterUI.view).
--   Under dem: yrkena med nivå. Klick visar recepten.
--   Höger:  cooldowns, raid lockouts och de senaste guldändringarna.
-- Vilken karaktär som visas sparas i db.characterUI.key; finns den inte längre visas den inloggade.
local W, L, Snap, Store = ns.W, ns.L, ns.Snap, ns.Store
local UI_Character = {}
ns.UI_Character = UI_Character

UI_Character.CDS, UI_Character.LOCKS, UI_Character.CHANGES, UI_Character.PROFS = 5, 4, 12, 5     -- högst så många rader i rutorna
local FEW, RIGHT_W, HEAD_H, GAP, CHIP_H, VIEW_H = 2, 300, 50, 10, 28, 30

local function money(v) return W.FormatMoney(v, true) end
local function signed(v) return (v > 0 and "+" or "") .. money(v) end

local COLS = {
  { key = "item", label = L.IT_ITEM, w = 0 },
  { key = "where", label = L.CP_WHERE, w = 110 },
  { key = "total", label = L.LG_QTY, w = 46, align = "RIGHT", defaultDesc = true },
  { key = "value", label = L.IT_VALUE, w = 84, align = "RIGHT", defaultDesc = true },
}

function UI_Character.Open(key)
  local db = ns.db
  db.characterUI.key = key
  local from = ns.UI.tabs and ns.UI.tabs:Current()
  if from and from ~= "character" then UI_Character.from = from end
  ns.UI:ShowTab("character")
end

local function firstOf(entries, key)
  for _, e in ipairs(entries) do if e.key == key then return e end end
end

-- Allt om en karaktär: { key, char, me, seen, gold, week, worth, items, unread = platser som inte lästs, rested, level,
-- profs (Recipes.Of), cds, locks (nil = aldrig läst), top = på högsta nivån, changes }.
function UI_Character.Model(db, key, now)
  local ch = Snap.Get(db, "char", key) or {}
  local m = { key = key, char = ch, me = key == ns.PlayerKey(), seen = ns.UI_Characters.LastSeen(db, key), unread = {}, cds = {}, changes = {} }
  m.gold = ns.Gold.Of(db, key)
  m.week = m.gold and ns.Gold.Change(db, key, 7 * 86400, now) or 0
  m.items, m.worth = ns.Inventory.Rows(db, { scope = { key = key } }), 0
  for _, r in ipairs(m.items) do m.worth = m.worth + r.value end
  for _, loc in ipairs(ns.Inventory.LOCS) do
    if not Snap.Get(db, "inv_" .. loc, key) then m.unread[#m.unread + 1] = loc end
  end
  m.level = ns.Leveling.Summary(db, key)
  m.top = (tonumber(ch.level) or 0) >= (ns.RS.Scanner.MaxLevel() or 60)
  if ns.UI.TabOn("rested") then m.rested = firstOf(ns.RS.Store.Entries(ns.RS.db, now), key) end
  if ns.UI.TabOn("cooldowns") then
    for _, e in ipairs(ns.CD.Store.Entries(ns.CD.db, ns.CD.COOLDOWNS, now, { showShort = db.cd.settings.showShort })) do
      if e.key == key then m.cds[#m.cds + 1] = e end
    end
  end
  m.gear = ns.Gear.Of(db, key)
  m.locks = ns.Lockouts.Of(db, key, now)
  m.profs = ns.Recipes.Of(db, key)
  if ns.UI.TabOn("ledger") then
    local rows = ns.Ledger.Rows(db, { scope = { key = key } })
    for i = 1, math.min(UI_Character.CHANGES, #rows) do m.changes[i] = rows[i] end
  end
  return m
end

-- "Bags, Bank"
local function where(r)
  local parts = {}
  for _, loc in ipairs(ns.Inventory.LOCS) do if r.by[loc] then parts[#parts + 1] = L["IT_" .. loc:upper()] end end
  return table.concat(parts, ", ")
end

function UI_Character.Build(page)
  local C, api = ns.UI_Characters, {}
  local function changed() api.Refresh() end
  local function key() return api.model.key end

  -- överst
  local icon = page:CreateTexture(nil, "ARTWORK")
  icon:SetSize(36, 36); icon:SetPoint("TOPLEFT", 2, -1)
  icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  local name = W.Label(page, "", "GameFontNormalLarge", "text")
  name:SetPoint("TOPLEFT", 48, -3)
  local sub = W.Label(page, "", "GameFontHighlight", "muted")
  sub:SetPoint("TOPLEFT", 48, -23)
  local back = W.GoldButton(page, L.CP_BACK, 70, 24, function()
    local to = UI_Character.from
    ns.UI:ShowTab(to and ns.UI.tabs:Has(to) and to or ns.UI.TabOn("characters") and "characters" or "home")
  end)
  back:SetPoint("TOPRIGHT", 0, -6)
  local more = W.GoldButton(page, L.CP_MORE, 70, 24, function(self) C.ShowMenu({ key = key() }, self, true) end)
  more:SetPoint("RIGHT", back, "LEFT", -8, 0)
  local pick = W.Select(page, 180, {}, nil, function(v) ns.db.characterUI.key = v; changed() end)
  pick:SetPoint("RIGHT", more, "LEFT", -8, 0)
  for _, l in ipairs({ name, sub }) do l:SetPoint("RIGHT", pick, "LEFT", -10, 0); l:SetJustifyH("LEFT"); l:SetWordWrap(false) end

  -- kort
  local row = CreateFrame("Frame", nil, page)
  row:SetPoint("TOPLEFT", 0, -HEAD_H); row:SetPoint("RIGHT", page, "RIGHT", 0, 0)
  row:SetHeight(ns.UI_Overview.CARD_H)
  local card = ns.UI_Overview.Card
  local cards = { gold = card(row, L.NAV_GOLD, function() C.ShowGold(key()) end), items = card(row, L.CP_ITEMS),
    level = card(row, L.CH_LEVEL, ns.UI.TabOn("leveling") and function()
      if api.model.level then ns.db.levelingUI.char = key(); ns.UI:ShowTab("leveling") end
    end or nil) }
  local shown = { cards.gold, cards.items, cards.level }
  if ns.UI.TabOn("rested") then
    cards.rested = card(row, L.PAGE_RESTED, function() ns.UI:ShowTab("rested") end)
    shown[4] = cards.rested
  end
  row:SetScript("OnSizeChanged", function() ns.UI_Overview.LayoutCards(row, shown) end)
  ns.UI_Overview.LayoutCards(row, shown)

  -- yrkena: en smal rad under korten, eller hur de läses
  local below = -HEAD_H - ns.UI_Overview.CARD_H - GAP
  local top, chips = below, {}
  local strip = CreateFrame("Frame", nil, page)
  strip:SetPoint("TOPLEFT", 0, below); strip:SetPoint("RIGHT", page, "RIGHT", 0, 0)
  strip:SetHeight(CHIP_H)
  for i = 1, UI_Character.PROFS do
    local c = W.Panel(strip, "row")
    c:SetHeight(CHIP_H)
    c.icon = c:CreateTexture(nil, "ARTWORK")
    c.icon:SetSize(16, 16); c.icon:SetPoint("LEFT", 8, 0)
    c.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    c.rank = W.Label(c, "", "GameFontHighlight", "text", "RIGHT")
    c.rank:SetPoint("RIGHT", -10, 0)
    c.title = W.Label(c, "", "GameFontHighlight", "text")
    c.title:SetPoint("LEFT", 30, 0); c.title:SetPoint("RIGHT", c.rank, "LEFT", -4, 0); c.title:SetWordWrap(false)
    c:EnableMouse(true)
    c:SetScript("OnMouseUp", function(self)
      if self.entry and self.entry.recipes and ns.UI.TabOn("recipes") then ns.UI_Recipes.Open(key(), self.entry.id) end
    end)
    c:SetScript("OnEnter", function(self)
      local p = self.entry
      if not p then return end
      GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
      GameTooltip:AddLine(p.name, 1, 0.82, 0.25)
      GameTooltip:AddLine(L.CP_PROF_TIP:format(p.rank, p.max), 0.9, 0.9, 0.9)
      if p.recipes then GameTooltip:AddLine(ns.Plural(p.recipes, L.RC_ONE, L.RC_MANY), 0.9, 0.9, 0.9) end
      if p.recipes and ns.UI.TabOn("recipes") then GameTooltip:AddLine(L.CP_PROF_CLICK, 0.6, 0.6, 0.6)
      elseif not p.recipes and ns.Recipes.HasRecipes(p.id) then GameTooltip:AddLine(L.CP_PROF_UNREAD, 1, 0.82, 0.25, true) end
      GameTooltip:Show()
    end)
    c:SetScript("OnLeave", function() GameTooltip:Hide() end)
    chips[i] = c
  end

  local noProfs = W.Label(page, L.CP_PROF_NONE, "GameFontHighlight", "dim")
  noProfs:SetPoint("TOPLEFT", 4, below - 7)

  -- vänster: namnen som väljer, och till höger om dem utrustningens nivå
  local views, viewNote = {}, W.Label(page, "", "GameFontHighlight", "muted", "RIGHT")
  for _, v in ipairs({ "gear", "items" }) do
    views[v] = W.SubButton(page, L["CP_VIEW_" .. v:upper()], function() ns.db.characterUI.view = v; changed() end)
  end

  -- vänster: det den har på sig, i två spalter
  local gear = W.Panel(page, "content")
  gear:SetPoint("BOTTOMRIGHT", -(RIGHT_W + 12), 0)
  gear.empty = W.Label(gear, L.CP_GEAR_UNREAD, "GameFontHighlight", "dim")
  gear.empty:SetPoint("TOPLEFT", 14, -14); gear.empty:SetPoint("RIGHT", -14, 0); gear.empty:SetJustifyH("LEFT")
  gear.rows = {}
  for col, slots in ipairs({ ns.Gear.LEFT, ns.Gear.RIGHT }) do
    for i, s in ipairs(slots) do
      local r = CreateFrame("Button", nil, gear)
      r.slot, r.col, r.at, r.label, r.blank = s[1], col, i, L["SLOT_" .. s[2]], "Interface\\PaperDoll\\UI-PaperDoll-Slot-" .. s[3]
      r:SetHighlightTexture(W.HIGHLIGHT, "ADD")
      r.icon = r:CreateTexture(nil, "ARTWORK")
      r.icon:SetPoint("LEFT", 6, 0)
      r.level = W.Label(r, "", "GameFontHighlight", "muted", "RIGHT")
      r.level:SetPoint("RIGHT", -8, 0); r.level:SetWidth(32)
      r.title = W.Label(r, "", "GameFontHighlight", "text")
      r.title:SetPoint("LEFT", r.icon, "RIGHT", 8, 0); r.title:SetPoint("RIGHT", r.level, "LEFT", -4, 0); r.title:SetWordWrap(false)
      r:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if self.entry then pcall(GameTooltip.SetHyperlink, GameTooltip, self.entry.link)
        else GameTooltip:AddLine(self.label, 1, 0.82, 0.25); GameTooltip:AddLine(L.CP_GEAR_EMPTY, 0.6, 0.6, 0.6) end
        GameTooltip:Show()
      end)
      r:SetScript("OnLeave", function() GameTooltip:Hide() end)
      -- shift-klick länkar föremålet i chatten, som i spelet
      r:SetScript("OnClick", function(self)
        if not (self.entry and IsModifiedClick and IsModifiedClick("CHATLINK") and HandleModifiedItemClick) then return end
        local link
        if C_Item and C_Item.GetItemInfo then local ok, _, full = pcall(C_Item.GetItemInfo, self.entry.link); link = ok and full end
        if link then pcall(HandleModifiedItemClick, link) end
      end)
      gear.rows[#gear.rows + 1] = r
    end
  end
  local function layoutGear()
    local w, h = gear:GetWidth() or 0, gear:GetHeight() or 0
    if w < 100 then w = 520 end
    local each, rowH = (w - 24) / 2, math.max(18, math.min(34, math.floor((h - 12) / #ns.Gear.LEFT)))
    for _, r in ipairs(gear.rows) do
      r:SetSize(each, rowH)
      r.icon:SetSize(math.min(24, rowH - 3), math.min(24, rowH - 3))
      r:ClearAllPoints(); r:SetPoint("TOPLEFT", 8 + (r.col - 1) * (each + 8), -6 - (r.at - 1) * rowH)
    end
  end

  -- vänster: föremålen
  local function itemName(id) return ns.Ledger.ItemName(id) end
  local items = W.Table(page, COLS, { sort = ns.db.characterUI.sort, noTitle = true, rowH = 28, headH = 22, font = "GameFontHighlight",
    rowTip = L.CP_ITEM_TIP,
    onRow = ns.UI_Items.AddIcon,
    fillRow = function(r, e, x, w) ns.UI_Items.PlaceIcon(r, r.cells[1], x, w, W.ItemIcon(e.item)) end,
    tooltipFn = function(e, tt) if tt.SetItemByID then pcall(tt.SetItemByID, tt, e.item) end end,
    onClick = function(e, button)
      if button == "RightButton" or not ns.UI.TabOn("items") then return end
      local o = ns.db.itemsUI
      o.account, o.loc, o.search = "all", "all", itemName(e.item)
      ns.UI:ShowTab("items")
    end })
  items:SetPoint("TOPLEFT", 0, top)
  items:SetPoint("BOTTOMRIGHT", -(RIGHT_W + 12), 0)
  local function cell(e, k)
    if k == "item" then return ns.UI_Items.Name(e.item, function() ns.Debounce("CharacterNames", 0.5, changed) end)
    elseif k == "where" then return W.Colored("muted", where(e))
    elseif k == "total" then return tostring(e.total)
    elseif k == "value" then return e.value > 0 and money(e.value) or W.Colored("dim", "-") end
    return ""
  end
  local function value(e, k)
    if k == "item" then return itemName(e.item):lower() elseif k == "where" then return where(e) end
    return e[k]
  end

  -- höger: rutor med en titel och en tid eller summa per rad
  local function box(title, max, onClick, tip)
    local b = ns.UI_Home.Box(page, title, max, onClick, tip)
    b:SetWidth(RIGHT_W)
    for _, r in ipairs(b.rows) do
      r.who:Hide(); r.extra:Hide()
      r.when:SetWidth(84)
      r.title:ClearAllPoints(); r.title:SetPoint("LEFT", 33, 0); r.title:SetPoint("RIGHT", r.when, "LEFT", -6, 0)
    end
    return b
  end
  local cds = box(L.PAGE_COOLDOWNS, UI_Character.CDS, function() ns.UI:ShowTab("cooldowns") end)
  local locks = box(L.HOME_LOCKS, UI_Character.LOCKS, nil, function(l, tt)
    tt:AddLine(l.name .. (l.diff and (" (" .. l.diff .. ")") or ""), 1, 0.82, 0.25)
    tt:AddLine(L.CH_LOCK_TIP:format(ns.Lockouts.Progress(l) or l.name, Store.FormatRemaining(l.exp - ns.Now()) or "?"), 0.9, 0.9, 0.9)
  end)
  local function toLedger()
    local o = ns.db.ledgerUI
    o.account, o.period, o.group, o.min, o.search = api.model.char.account or "all", "all", "all", 0, key()
    ns.UI:ShowTab("ledger")
  end
  local changes = box(L.CP_CHANGES, UI_Character.CHANGES, toLedger, function(r, tt)
    tt:AddLine(ns.UI_Ledger.What(r), 1, 0.82, 0.25)
    tt:AddLine(ns.UI_Ledger.TypeLabel(r.e.type) .. "  |  " .. L.CH_AGO:format(W.Ago(r.e.t, ns.Now())), 0.8, 0.8, 0.8)
    if r.e.who and r.e.who ~= "" then tt:AddLine(r.e.who, 0.8, 0.8, 0.8) end
  end)

  -- Varje ruta får några rader; det som blir över ger dem fler, uppifrån och ner. Ryms inte en ruta visas den inte.
  local function layout(m)
    noProfs:SetShown(#m.profs == 0)
    noProfs:SetText(Snap.Get(ns.db, "prof", m.key) and L.CP_PROF_NO or L.CP_PROF_NONE)
    top = below - CHIP_H - GAP
    items:SetPoint("TOPLEFT", 0, top - VIEW_H)
    gear:SetPoint("TOPLEFT", 0, top - VIEW_H)
    views.gear:ClearAllPoints(); views.gear:SetPoint("TOPLEFT", 2, top + 2)
    views.items:ClearAllPoints(); views.items:SetPoint("LEFT", views.gear, "RIGHT", 12, 0)
    viewNote:ClearAllPoints(); viewNote:SetPoint("LEFT", views.items, "RIGHT", 8, 0)
    viewNote:SetPoint("RIGHT", page, "RIGHT", -(RIGHT_W + 16), 0)
    layoutGear()
    local w = page:GetWidth() or 0
    if w < 100 then w = 840 end
    local each = (w - 8 * (#chips - 1)) / #chips
    for i, c in ipairs(chips) do
      c:SetWidth(each)
      c:ClearAllPoints(); c:SetPoint("LEFT", strip, "LEFT", (i - 1) * (each + 8), 0)
    end
    local H = (page:GetHeight() or 0) + top
    local list = {}
    if #m.cds > 0 then list[#list + 1] = { box = cds, want = math.min(#m.cds, UI_Character.CDS) } end
    if m.top or #(m.locks or {}) > 0 then list[#list + 1] = { box = locks, want = math.min(#(m.locks or {}), UI_Character.LOCKS) } end
    if ns.UI.TabOn("ledger") then list[#list + 1] = { box = changes, want = #m.changes } end
    local left, fits = H, {}
    for _, b in ipairs(list) do
      b.n = math.min(b.want, FEW)
      local h = ns.UI_Home.BoxHeight(b.n)
      if h <= left + 1 then fits[#fits + 1] = b; left = left - h - GAP end
    end
    list = fits
    left = math.floor((left + GAP) / ns.UI_Home.LINE_H)
    for _, b in ipairs(list) do
      local extra = math.max(0, math.min(left, b.want - b.n))
      b.n, left = b.n + extra, left - extra
    end
    cds:Hide(); locks:Hide(); changes:Hide()
    local y = 0
    for _, b in ipairs(list) do
      b.box:SetLines(b.n)
      b.box:ClearAllPoints(); b.box:SetPoint("TOPRIGHT", page, "TOPRIGHT", 0, top - y)
      b.box:Show()
      y = y + ns.UI_Home.BoxHeight(b.n) + GAP
    end
  end

  local function fillCards(m)
    cards.gold.value:SetText(m.gold and money(m.gold) or "-")
    cards.gold.sub:SetText(m.gold and (m.week == 0 and L.CP_WEEK_SAME or L.CP_WEEK:format(W.Colored(m.week > 0 and "good" or "bad", signed(m.week)))) or L.CP_NOT_READ)
    cards.items.value:SetText(m.worth > 0 and money(m.worth) or "-")
    local missing = {}
    for i, loc in ipairs(m.unread) do missing[i] = L["IT_" .. loc:upper()] end
    cards.items.sub:SetText(#missing > 0 and L.CP_UNREAD:format(table.concat(missing, ", ")) or ns.Plural(#m.items, L.IT_ONE, L.IT_MANY))
    local s = m.level
    cards.level.value:SetText(m.char.level and tostring(m.char.level) or "?")
    cards.level.sub:SetText(m.top and L.CH_MAX or s and s.max and s.max > 0 and s.xp
      and (("%d%%"):format(math.floor(s.xp / s.max * 100)) .. (s.eta and ("  |  " .. L.CP_NEXT:format(Store.FormatRemaining(s.eta) or "?")) or "")) or "")
    if cards.rested then
      local r = m.rested
      cards.rested.value:SetText(r and r.est and W.Colored(r.full and "good" or "text", ns.RS.Store.Percent(r.est.share)) or "-")
      cards.rested.sub:SetText(not r and (m.top and L.CH_MAX or L.CP_NOT_READ) or r.maxed and L.CH_MAX or r.full and L.HOME_RESTED
        or r.remaining < math.huge and L.CH_RESTED_TIP:format(Store.FormatRemaining(r.remaining) or "?") or "")
    end
  end

  function api.Refresh()
    local db, now = ns.db, ns.Now()
    local o = db.characterUI
    if not (o.key and Snap.Get(db, "char", o.key)) then o.key = ns.PlayerKey() end
    local m = UI_Character.Model(db, o.key, now)
    api.model = m
    icon:SetTexture(C.ClassIcon(m.char.class))
    name:SetText(C.ClassColor(m.char.class) .. m.key .. "|r")
    local parts = { C.ClassName(m.char.class) }
    if select(2, ns.Counts()) > 1 then parts[2] = ns.AccountLabel(m.char.account) end
    parts[#parts + 1] = m.me and W.Colored("good", L.CP_PLAYING) or m.seen > 0 and L.CP_SEEN:format(W.Ago(m.seen, now)) or nil
    if db.hidden[m.key] then parts[#parts + 1] = L.BADGE_HIDDEN end
    sub:SetText(table.concat(parts, "  |  "))
    pick.options = {}
    for _, e in ipairs(Store.Chars(db)) do
      if not db.hidden[e.key] or e.key == m.key then pick.options[#pick.options + 1] = { value = e.key, label = C.ClassColor(e.char.class) .. e.key .. "|r" } end
    end
    pick:SetValue(m.key)
    fillCards(m)

    for i, c in ipairs(chips) do
      local p = m.profs[i]
      c.entry = p
      c:SetShown(p ~= nil)
      if p then
        c.icon:SetTexture(ns.Recipes.ICONS[p.id] or "Interface\\Icons\\INV_Misc_QuestionMark")
        c.title:SetText(p.name)
        c.rank:SetText(W.Colored(p.rank >= p.max and p.max > 0 and "good" or "text", tostring(p.rank)))
      end
    end
    for i, r in ipairs(cds.rows) do
      local e = m.cds[i]
      r.entry = e
      if e then
        r.icon:SetTexture(e.def.essences and ns.UI_Home.ICONS.study or W.ItemIcon(e.def.item or e.def.spells[1][4]))
        r.title:SetText(e.def.name)
        r.when:SetText(e.ready and W.Colored("good", L.CP_READY) or e.unknown and W.Colored("dim", "?") or Store.FormatRemaining(e.remaining) or "")
      end
    end
    for i, r in ipairs(locks.rows) do
      local l = m.locks and m.locks[i]
      r.entry = l
      if l then
        local p = ns.Lockouts.Progress(l)
        r.icon:SetTexture(ns.UI_Home.ICONS.lock)
        r.title:SetText(l.name .. (p and W.Colored("dim", "  " .. p) or ""))
        r.when:SetText(W.Colored("muted", Store.FormatRemaining(l.exp - now) or ""))
      end
    end
    locks.empty:SetText(not m.locks and L.CP_LOCK_UNREAD or #m.locks == 0 and L.CP_LOCK_NONE or "")
    for i, r in ipairs(changes.rows) do
      local e = m.changes[i]
      r.entry = e
      if e then
        r.icon:SetTexture(ns.UI_Ledger.Icon(e.e.item, e.e.type, e.group))
        r.title:SetText(e.e.item and ns.UI_Items.Name(e.e.item, function() ns.Debounce("CharacterNames", 0.5, changed) end) or ns.UI_Ledger.What(e) .. (e.e.who and e.e.who ~= "" and not e.e.name and W.Colored("dim", "  " .. e.e.who) or ""))
        r.when:SetText(W.Colored(e.group == "transfer" and "dim" or e.e.copper > 0 and "good" or "bad", signed(e.e.copper)))
      end
    end
    changes.empty:SetText(#m.changes == 0 and L.CP_NO_CHANGES or "")
    layout(m)
    local onGear = ns.db.characterUI.view ~= "items"
    views.gear.on, views.items.on = onGear, not onGear
    views.gear:Restyle(); views.items:Restyle()
    gear:SetShown(onGear); items:SetShown(not onGear)
    local g = m.gear
    local note = onGear and g and g.level and L.CP_GEAR_LEVEL:format(math.floor(g.level + 0.5)) or ""
    if onGear and g and g.empty > 0 then note = note .. (note ~= "" and "  |  " or "") .. ns.Plural(g.empty, L.CP_GEAR_ONE, L.CP_GEAR_MANY) end
    viewNote:SetText(note)
    gear.empty:SetShown(g == nil)
    for _, r in ipairs(gear.rows) do
      local e = g and g.bySlot[r.slot]
      r.entry = e
      r:SetShown(g ~= nil and (e ~= nil or not (r.slot == 18 or (r.slot == 17 and g.twoHanded))))   -- det som inte räknas som tomt syns inte
      r.icon:SetTexture(e and W.ItemIcon(e.item) or r.blank)
      r.title:SetText(e and ns.UI_Items.Name(e.item, function() ns.Debounce("CharacterNames", 0.5, changed) end) or W.Colored("dim", r.label .. ": " .. L.CP_GEAR_EMPTY))
      r.level:SetText(e and e.ilvl and tostring(e.ilvl) or "")
    end
    items:Render(m.items, nil, cell, value, L.CP_NO_ITEMS)   -- efter layout: hur många rader som får plats
  end
  page:SetScript("OnSizeChanged", function() if api.model then layout(api.model) end end)
  api.OnShow = api.Refresh
  api.gear, api.views, api.viewNote = gear, views, viewNote
  api.name, api.sub, api.cards, api.items, api.chips, api.cds, api.locks, api.changes = name, sub, cards, items, chips, cds, locks, changes
  api.back, api.more, api.pick = back, more, pick
  api.Refresh()
  return api
end
