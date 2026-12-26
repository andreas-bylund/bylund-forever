local ADDON, ns = ...
-- Pop-upen "While you were away": ett enda fönster för allt som är klart: brev som går ut, cooldowns och rested.
-- (Före 0.18.0 hade cooldowns och rested varsitt fönster.) Filen läses in efter modulerna, så att deras egna
-- kontroller vid inloggning och på Tick redan har körts när pop-upen räknar.
--   Källor: Away.SOURCES, i den ordning de visas. En källa ger poster, märken för "sett" och hur en rad fylls.
--           Vilka som är med väljs under Settings > Reminders.
--   Visas:  vid inloggning, och medan du spelar, när det finns något du inte redan har stängt pop-upen för.
--           "OK", krysset, Esc eller en klickad rad = sett. "Remind me..." tystar allt i 15 min-2 h. Båda gäller över
--           inloggningar och karaktärsbyten. Aldrig i strid: då väntar den till striden är slut.
--   Klick på en rad öppnar sidan som hör till.
local W, L, Snap = ns.W, ns.L, ns.Snap
local Away = {}
ns.Away = Away

Away.SNOOZE_CHOICES = { 15, 30, 60, 120 }   -- minuter i "Remind me..."-menyn
local ROW, MAX_ROWS, WIDTH = 40, 7, 460

local function colored(key, class)
  if not class then
    local ch = Snap.Get(ns.db, "char", key)
    class = ch and ch.class
  end
  return ns.UI_Characters.ClassColor(class) .. key .. "|r"
end

-- En modul är med när dess sida är på och den gamla addonen inte sköter notiserna själv.
local function moduleOn(m, page) return m.db.settings.popup and not m.OldLoaded() and ns.UI.TabOn(page) end

-- on() = med i pop-upen, sound() = ljud när källan har något nytt, list(now) = poster, fresh(poster) = de som inte är
-- sedda, dismiss(poster) = sett, intro(poster) = text överst, fill(rad, post, ny) = raden.
Away.SOURCES = {
  { key = "mail", page = "items",
    on = function() return ns.db.settings.mailPopup end,
    sound = function() return false end,
    list = function(now)
      local db, out, near = ns.db, {}, {}
      for _, m in ipairs(ns.Inventory.Expiring(db, now)) do
        near[m.key] = true
        if m.exp - now > 0 then out[#out + 1] = m end
      end
      for key in pairs(db.away.seen) do if not near[key] then db.away.seen[key] = nil end end
      return out
    end,
    fresh = function(list)
      local out = {}
      for _, m in ipairs(list) do if ns.db.away.seen[m.key] ~= m.exp then out[#out + 1] = m end end
      return out
    end,
    dismiss = function(list) for _, m in ipairs(list) do ns.db.away.seen[m.key] = m.exp end end,
    intro = function(list) return L.AWAY_MAIL:format(#list) end,
    fill = function(row, m)
      local n = 0
      local rec = Snap.Get(ns.db, "inv_mail", m.key)
      for _, it in pairs(rec and rec.items or {}) do n = n + (it.n or 0) + (it.b or 0) end
      row.icon:SetTexture(ns.UI_Home.ICONS.mail)
      row.title:SetText(colored(m.key) .. "  " .. L.HOME_MAIL)
      row.sub:SetText(L.HOME_MAIL_LEFT:format(ns.Plural(n, L.HOME_ITEM, L.HOME_ITEMS_N), ns.Store.FormatRemaining(m.exp - ns.Now()) or "?"))
      row:SetBadge("", "dim")
    end },
  { key = "cd", page = "cooldowns",
    on = function() return moduleOn(ns.CD, "cooldowns") end,
    sound = function() return ns.CD.db.settings.sound end,
    list = function(now)
      ns.CD.Alerts.Prune(ns.CD.db, ns.CD.COOLDOWNS, now)
      return ns.CD.Alerts.ReadyList(ns.CD.db, ns.CD.COOLDOWNS, now, ns.PlayerKey())
    end,
    fresh = function(list) return ns.CD.Alerts.Fresh(list, ns.CD.db.popupSeen) end,
    dismiss = function(list) ns.CD.Alerts.Dismiss(ns.CD.db, list) end,
    intro = function(list) return L.AWAY_CD:format(#list) end,
    fill = function(row, e, new) ns.CD.UI_Ready.Fill(row, e, new) end },
  { key = "rested", page = "rested",
    on = function() return moduleOn(ns.RS, "rested") end,
    sound = function() return ns.RS.db.settings.sound end,
    list = function(now)
      ns.RS.Alerts.Prune(ns.RS.db, ns.RS.Alerts.List(ns.RS.db, now, nil))
      return ns.RS.Alerts.List(ns.RS.db, now, ns.PlayerKey())
    end,
    fresh = function(list) return ns.RS.Alerts.Fresh(list, ns.RS.db.popupSeen) end,
    dismiss = function(list) ns.RS.Alerts.Dismiss(ns.RS.db, list) end,
    intro = function(list)
      local full = 0
      for _, e in ipairs(list) do if e.full then full = full + 1 end end
      local parts = {}
      if full > 0 then parts[1] = L.AWAY_FULL:format(full) end
      if #list > full then parts[#parts + 1] = L.AWAY_SOON:format(#list - full) end
      return table.concat(parts, "  |  ")
    end,
    fill = function(row, e) ns.RS.UI_Ready.Fill(row, e) end },
}

-- Det som ska visas nu: { rows = { { src, e, new }, ... }, lists = { { src, list }, ... }, fresh = antal nya, sound }.
function Away.Model(now)
  local m = { rows = {}, lists = {}, fresh = 0, sound = false }
  for _, src in ipairs(Away.SOURCES) do
    if src.on() then
      local list = src.list(now)
      local new = {}
      for _, e in ipairs(src.fresh(list)) do new[e] = true; m.fresh = m.fresh + 1; m.sound = m.sound or src.sound() end
      if #list > 0 then m.lists[#m.lists + 1] = { src = src, list = list } end
      for _, e in ipairs(list) do m.rows[#m.rows + 1] = { src = src, e = e, new = new[e] } end
    end
  end
  return m
end

local soundAt = 0
function Away.Sound()
  local now = ns.Now()
  if not PlaySound or now - soundAt < 2 then return end
  soundAt = now
  pcall(PlaySound, SOUNDKIT and SOUNDKIT.READY_CHECK or 8960)
end

local function inCombat() return InCombatLockdown and select(2, pcall(InCombatLockdown)) == true end

-- Visa pop-upen, eller uppdatera den om den redan syns. force = även det som är sett och trots "Remind me...".
-- login = första kontrollen i sessionen (rubriken "While you were away").
function Away.Popup(force, login)
  local db = ns.db
  if not db then return false end
  local now = ns.Now()
  local m = Away.Model(now)
  if db.away.snooze and now >= db.away.snooze then db.away.snooze = nil end
  if Away:IsShown() then
    if #m.rows == 0 then Away:Hide(true) else Away:Fill(m) end
    return true
  end
  if #m.rows == 0 then
    if force then ns.Print(L.AWAY_NOTHING) end
    return false
  end
  if not force then
    if db.away.snooze or m.fresh == 0 then return false end
    if inCombat() then Away.waitCombat = true; Away.waitLogin = login; return false end
  end
  Away:Build()
  Away.frame:SetTitle(login and L.AWAY_TITLE or L.AWAY_TITLE_NOW)
  Away:Fill(m)
  Away.frame:Show(); Away.frame:Raise()
  if m.sound then Away.Sound() end
  return true
end

-- ---------------------------------------------------------------- fönstret
function Away:Build()
  if self.frame then return end
  local f = W.Window(ADDON .. "Away", L.AWAY_TITLE, WIDTH, 240, { db = ns.db.away.window, onHide = function()
    if Away.quiet or not Away.model then return end
    for _, l in ipairs(Away.model.lists) do l.src.dismiss(l.list) end
  end })
  self.frame = f
  local c = f.content

  f.intro = W.Label(c, "", "GameFontHighlight", "muted")
  f.intro:SetPoint("TOPLEFT", 14, -12); f.intro:SetPoint("RIGHT", -14, 0)
  f.intro:SetJustifyH("LEFT"); f.intro:SetWordWrap(false)

  f.ok = W.GoldButton(c, L.AWAY_OK, 90, 24, function() f:Hide() end)
  f.ok:SetPoint("BOTTOMRIGHT", -12, 10)
  -- "Remind me...": meny med 15 min / 30 min / 1 h / 2 h; senaste valet är markerat
  f.later = W.GoldButton(c, L.AWAY_LATER, 130, 24, function(self) Away:LaterMenu(self) end)
  f.later:SetPoint("RIGHT", f.ok, "LEFT", -8, 0)
  W.Tooltip(f.later, L.AWAY_LATER, L.AWAY_LATER_TIP)
  f.open = W.GoldButton(c, L.AWAY_OPEN, 100, 24, function() Away:Open("home") end)
  f.open:SetPoint("BOTTOMLEFT", 12, 10)

  f.list = W.VirtualList(c, ROW, { onClick = function(r) Away:Open(r.src.page, r.src.key == "mail") end })
  f.list:SetPoint("TOPLEFT", f.intro, "BOTTOMLEFT", 0, -10)
  f.list:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", -12, 48)
end

function Away:Fill(m)
  self:Build()
  self.model = m
  local f, parts = self.frame, {}
  for i, l in ipairs(m.lists) do parts[i] = l.src.intro(l.list) end
  f.intro:SetText(table.concat(parts, "  |  "))
  local rows = math.min(math.max(#m.rows, 1), MAX_ROWS)
  f:SetSize(WIDTH, 52 + 18 + 12 + 14 + 10 + rows * ROW + 50 + (#m.rows > MAX_ROWS and 10 or 0))
  f.list:Render(m.rows, function(row, r)
    row.tipItem, row.tipSpell = nil, nil
    row:SetSelected(false)
    r.src.fill(row, r.e, r.new)
  end)
end

function Away:IsShown() return self.frame ~= nil and self.frame:IsShown() end

-- quiet = stäng utan att markera som sett ("Remind me...", eller listan blev tom).
function Away:Hide(quiet)
  if not self.frame then return end
  self.quiet = quiet
  self.frame:Hide()
  self.quiet = nil
end

function Away:Open(page, mail)
  self:Hide()
  if not ns.UI.TabOn(page) then page = "home" end
  if mail then ns.db.itemsUI.account, ns.db.itemsUI.loc = "all", "mail" end
  ns.UI:ShowTab(page)
end

-- 15 -> "15 min", 60 -> "1 hour", 120 -> "2 hours"
function Away.MinutesText(m)
  if m % 60 == 0 then return m == 60 and L.AWAY_HOUR or L.AWAY_HOURS:format(m / 60) end
  return L.AWAY_MIN:format(m)
end

function Away:Snooze(minutes)
  local db = ns.db
  db.away.minutes = minutes
  db.away.snooze = math.floor(ns.Now() + minutes * 60)
  self:Hide(true)
  ns.Print(L.AWAY_SNOOZED:format(Away.MinutesText(minutes), date and date("%H:%M", db.away.snooze) or "?"))
end

function Away:LaterMenu(anchor)
  local items = { { text = L.AWAY_LATER, header = true } }
  for _, m in ipairs(Away.SNOOZE_CHOICES) do
    items[#items + 1] = { text = L.AWAY_IN:format(Away.MinutesText(m)), checked = m == ns.db.away.minutes,
      onClick = function() Away:Snooze(m) end }
  end
  W.ShowPopup(anchor, items, 160)
end

-- ---------------------------------------------------------------- när den kontrolleras
ns:On("Login", function()
  if C_Timer and C_Timer.After then
    -- strax efter modulernas egen första läsning (3 s)
    C_Timer.After(3.5, function() Away.started = true; Away.Popup(false, true) end)
  end
end)
ns:On("Tick", function() if Away.started then Away.Popup(false) end end)
ns:On("CombatEnd", function()
  if not Away.waitCombat then return end
  Away.waitCombat = false
  Away.Popup(false, Away.waitLogin)
end)
ns:On("DataChanged", function()
  if Away:IsShown() then ns.Debounce("AwayPopup", 0.2, function() if Away:IsShown() then Away.Popup(false) end end) end
end)
