local ADDON, ns = ...
-- Sidan "Characters: Leveling": hur varje karaktär har levlat (Leveling.lua).
--   Överst: karaktär ("All characters" eller en), och knappen "Read /played".
--   All characters:  överst målet "alla klasser till 60" (Leveling.Goal): en stapel för allt, räknad i XP, och en
--                    liten stapel per klass (karaktären som kommit längst). Sedan en rad per karaktär i samma stil som
--                    Everyone, med en stapel för leveln som pågår. Klick på en rad visar den karaktären.
--   En karaktär:     Level, Reached, Time, XP, XP/h, From quests. Sista raden är leveln som pågår.
-- Valet sparas i db.levelingUI.
local W, L, Snap = ns.W, ns.L, ns.Snap
local UI_Leveling = {}
ns.UI_Leveling = UI_Leveling

-- 14230 -> "14.2k"
function UI_Leveling.Short(n)
  if not n then return "-" end
  if n >= 1000000 then return ("%.2fM"):format(n / 1000000) end
  if n >= 10000 then return ("%.1fk"):format(n / 1000) end
  return tostring(math.floor(n))
end
local short = UI_Leveling.Short
local function dur(secs) return ns.Store.FormatRemaining(secs) or "-" end

local function pct(v) return ("%.1f%%"):format(math.floor((v or 0) * 1000) / 10) end
local function className(class)
  local n = LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[class]
  return n or (class:sub(1, 1) .. class:sub(2):lower())
end
local function classRGB(class)
  local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
  if c and c.r then return c.r, c.g, c.b end
  return 0.8, 0.8, 0.8
end

-- En enkel stapel: bakgrund och en fyllning vars bredd följer värdet (0-1).
local function Bar(parent, h)
  local b = CreateFrame("Frame", nil, parent)
  b:SetHeight(h)
  b.bg = b:CreateTexture(nil, "BACKGROUND")
  b.bg:SetAllPoints()
  b.bg:SetColorTexture(1, 1, 1, 0.08)
  b.fill = b:CreateTexture(nil, "ARTWORK")
  b.fill:SetPoint("TOPLEFT")
  b.fill:SetPoint("BOTTOMLEFT")
  b.fill:SetColorTexture(0.3, 0.8, 0.4, 1)
  b.value = 0
  function b:Paint()
    local w = tonumber(self:GetWidth()) or 0
    local fw = w * self.value
    self.fill:SetShown(fw >= 1)
    if fw >= 1 then self.fill:SetWidth(fw) end
  end
  function b:SetValue(v) self.value = math.max(0, math.min(1, tonumber(v) or 0)); self:Paint() end
  function b:SetColor(r, g, bl) self.fill:SetColorTexture(r, g, bl, 1) end
  b:SetScript("OnSizeChanged", function(self) self:Paint() end)
  return b
end
UI_Leveling.Bar = Bar

local CHARS = {
  { key = "char", label = L.LV_CHAR, w = 0 },
  { key = "level", label = L.LV_LEVEL, w = 54, align = "RIGHT", defaultDesc = true },
  { key = "progress", label = "    " .. L.LV_THIS, w = 210, defaultDesc = true },
  { key = "eta", label = L.LV_ETA, w = 100, align = "RIGHT" },
  { key = "rate", label = L.LV_RATE_NOW, w = 84, align = "RIGHT", defaultDesc = true },
  { key = "avg", label = L.LV_AVG, w = 104, align = "RIGHT", defaultDesc = true },
}
local LEVELS = {
  { key = "level", label = L.LV_LEVEL, w = 60, defaultDesc = true },
  { key = "t", label = L.LV_REACHED, w = 0, defaultDesc = true },
  { key = "secs", label = L.LV_TIME, w = 100, align = "RIGHT", defaultDesc = true },
  { key = "xp", label = L.LV_XP, w = 110, align = "RIGHT", defaultDesc = true },
  { key = "rate", label = L.LV_RATE, w = 100, align = "RIGHT", defaultDesc = true },
  { key = "quest", label = L.LV_QUESTS, w = 110, align = "RIGHT", defaultDesc = true },
}

function UI_Leveling.Build(page)
  local db = ns.db
  local api = {}
  local function changed() api.Refresh() end

  local char = W.Select(page, 220, { { value = "", label = L.LV_ALL } }, db.levelingUI.char or "", function(v)
    db.levelingUI.char = v ~= "" and v or nil
    changed()
  end)
  char:SetPoint("TOPLEFT", 0, 0)
  local back = W.GoldButton(page, L.LV_BACK, 130, 22, function() db.levelingUI.char = nil; changed() end)
  back:SetPoint("LEFT", char, "RIGHT", 8, 0)
  local played = W.GoldButton(page, L.LV_PLAYED, 120, 22, function() ns.Leveling.RequestPlayed() end)
  played:SetPoint("TOPRIGHT", 0, 0)
  W.Tooltip(played, L.LV_PLAYED, L.LV_PLAYED_TIP)

  local summary = W.Label(page, "", "GameFontHighlight", "text")
  summary:SetPoint("TOPLEFT", char, "BOTTOMLEFT", 4, -8)
  summary:SetPoint("RIGHT", page, "RIGHT", -4, 0)
  summary:SetJustifyH("LEFT")
  summary:SetWordWrap(false)

  -- målet: alla klasser till 60
  local goal = CreateFrame("Frame", nil, page)
  goal:SetPoint("TOPLEFT", char, "BOTTOMLEFT", 0, -12)
  goal:SetPoint("RIGHT", page, "RIGHT", 0, 0)
  goal:SetHeight(72)
  goal.text = W.Label(goal, "", "GameFontHighlight", "text")
  goal.text:SetPoint("TOPLEFT", 4, 0)
  goal.text:SetPoint("RIGHT", goal, "RIGHT", -4, 0)
  goal.text:SetJustifyH("LEFT")
  goal.text:SetWordWrap(false)
  goal.bar = Bar(goal, 12)
  goal.bar:SetPoint("TOPLEFT", 4, -18)
  goal.bar:SetPoint("RIGHT", goal, "RIGHT", -4, 0)
  goal.bar:EnableMouse(true)
  W.Tooltip(goal.bar, L.LV_GOAL_TITLE:format(ns.Leveling.GOAL), L.LV_GOAL_TIP)
  goal.cells = {}
  for i = 1, #ns.Leveling.CLASSES do
    local cell = CreateFrame("Button", nil, goal)
    cell:SetHeight(30)
    cell.bar = Bar(cell, 6)
    cell.bar:SetPoint("TOPLEFT", 0, 0)
    cell.bar:SetPoint("RIGHT", cell, "RIGHT", -6, 0)
    cell.name = W.Label(cell, "", "GameFontHighlightSmall", "text")
    cell.name:SetPoint("TOPLEFT", cell.bar, "BOTTOMLEFT", 0, -3)
    cell.name:SetPoint("RIGHT", cell, "RIGHT", -6, 0)
    cell.name:SetJustifyH("LEFT")
    cell.name:SetWordWrap(false)
    cell:SetScript("OnEnter", function(self)
      local c = self.data
      if not c or not GameTooltip then return end
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      local r, g, b = classRGB(c.class)
      GameTooltip:AddLine(className(c.class), r, g, b)
      if not c.key then
        GameTooltip:AddLine(L.LV_GOAL_CLASS_NONE, 0.8, 0.8, 0.8, true)
      else
        GameTooltip:AddLine(L.LV_GOAL_CLASS:format(c.key, c.level), 1, 1, 1)
      end
      if c.done then
        GameTooltip:AddLine(L.LV_GOAL_CLASS_DONE, 0.3, 0.9, 0.4)
      else
        GameTooltip:AddLine(L.LV_GOAL_CLASS_PCT:format(pct(c.pct), ns.Leveling.GOAL), 0.8, 0.8, 0.8)
        GameTooltip:AddLine(L.LV_GOAL_CLASS_LEFT:format(short(c.left)), 0.8, 0.8, 0.8)
        if c.secs then GameTooltip:AddLine(L.LV_GOAL_CLASS_TIME:format(dur(c.secs)), 0.8, 0.8, 0.8) end
      end
      GameTooltip:Show()
    end)
    cell:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    cell:SetScript("OnClick", function(self)
      local c = self.data
      if c and c.key and not c.done and ns.Leveling.Summary(ns.db, c.key) then db.levelingUI.char = c.key; changed() end
    end)
    goal.cells[i] = cell
  end
  function goal:Layout()
    local w = tonumber(self:GetWidth()) or 0
    if w <= 0 then w = 760 end
    local cw = math.floor((w - 8) / #self.cells)
    for i, cell in ipairs(self.cells) do
      cell:ClearAllPoints()
      cell:SetPoint("TOPLEFT", self, "TOPLEFT", 4 + (i - 1) * cw, -38)
      cell:SetWidth(cw)
    end
  end
  goal:SetScript("OnSizeChanged", function(self) self:Layout() end)
  goal:Layout()
  function goal:Fill(g)
    local text = L.LV_GOAL:format(g.cap, pct(g.pct), g.done, g.count, short(g.left))
    if g.secs and g.left > 0 then text = text .. L.LV_GOAL_TIME:format(dur(g.secs)) end
    self.text:SetText(text)
    self.bar:SetValue(g.pct)
    local good = W.ThemeColor("good")
    if type(good) == "table" and good[1] then self.bar:SetColor(good[1], good[2], good[3]) end
    for i, cell in ipairs(self.cells) do
      local c = g.classes[i]
      cell.data = c
      cell:SetShown(c ~= nil)
      if c then
        local r, gr, b = classRGB(c.class)
        cell.bar:SetColor(r, gr, b)
        cell.bar:SetValue(c.pct)
        local who = ns.UI_Characters.ClassColor(c.class) .. className(c.class) .. "|r"
        cell.name:SetText(who .. " " .. (c.key and tostring(c.level) or W.Colored("dim", "-")) .. W.Colored("dim", "  " .. pct(c.pct)))
      end
    end
  end

  local C, chars = ns.UI_Characters, nil
  local function capped(s) return (s.level or 0) >= ns.Leveling.GOAL end
  chars = W.Table(page, CHARS, { sort = db.levelingUI.sort, defaultSort = { key = "level", desc = true }, noTitle = true,
    rowH = C.ROW_H, headH = 22, font = "GameFontHighlight", rowTip = L.LV_ROW_TIP,
    onClick = function(s, button, row)
      if button == "RightButton" then C.ShowMenu(s, row) return end
      db.levelingUI.char = s.key; changed()
    end,
    tooltipFn = function(s, tt)
      tt:AddLine(s.key, 1, 0.82, 0.25)
      if s.max and not capped(s) then tt:AddLine(L.LV_TIP_XP:format(short(s.xp), short(s.max)), 0.9, 0.9, 0.9) end
      if s.levels > 0 then tt:AddLine(L.LV_TIP_TRACKED:format(ns.Plural(s.levels, L.LV_ONE_LEVEL, L.LV_MANY_LEVELS)), 0.9, 0.9, 0.9) end
    end,
    onRow = C.CreateRow,
    fillRow = function(r, s, x, w)
      C.FillRow(r, x, w, s.key, Snap.Get(db, "char", s.key) or {})
      if capped(s) then C.FillMeter(r, chars, "progress", nil, W.Colored("dim", L.CH_MAX))
      elseif not s.max or s.max <= 0 then C.FillMeter(r, chars, "progress", nil, W.Colored("dim", "-"))
      else
        local p = s.xp / s.max
        C.FillMeter(r, chars, "progress", p, ("%d%%"):format(math.floor(p * 100)), s.secs and s.secs > 0 and L.LV_SO_FAR:format(dur(s.secs)) or "", "title")
      end
    end })
  local levels = W.Table(page, LEVELS, { sort = db.levelingUI.levelSort, noTitle = true, rowH = 24, font = "GameFontHighlight",
    tooltipFn = function(r, tt)
      tt:AddLine(L.LV_LEVEL .. " " .. r.level, 1, 0.82, 0.25)
      if not r.exact then tt:AddLine(L.LV_PARTIAL_TIP, 0.8, 0.8, 0.8, true) end
      if r.current then tt:AddLine(L.LV_CURRENT_TIP, 0.8, 0.8, 0.8, true) end
    end })
  chars:SetPoint("TOPLEFT", goal, "BOTTOMLEFT", 0, -6)
  chars:SetPoint("BOTTOMRIGHT", 0, 0)
  levels:SetPoint("TOPLEFT", summary, "BOTTOMLEFT", -4, -8)
  levels:SetPoint("BOTTOMRIGHT", 0, 0)

  local function charCell(s, key)
    if key == "char" then
      return ""   -- namnet och stapeln ritas av fillRow
    elseif key == "level" then return tostring(s.level or "?")
    elseif key == "rate" then return s.rate and short(s.rate) or W.Colored("dim", "-")
    elseif key == "eta" then return s.eta and dur(s.eta) or W.Colored("dim", "-")
    elseif key == "avg" then return s.avg and short(s.avg) or W.Colored("dim", "-") end
    return ""
  end
  local function charValue(s, key)
    if key == "char" then return s.key:lower()
    elseif key == "progress" then return capped(s) and 2 or s.max and s.max > 0 and s.xp / s.max or 0
    elseif key == "eta" then return s.eta or math.huge end
    return s[key] or 0
  end
  local function levelCell(r, key)
    if key == "level" then return tostring(r.level) .. (r.exact and "" or W.Colored("dim", " *"))
    elseif key == "t" then
      if r.current then return W.Colored("good", L.LV_IN_PROGRESS:format(math.floor(r.xp / r.max * 100))) end
      return date and date("%d %b %Y %H:%M", r.t) or tostring(r.t)
    elseif key == "secs" then return dur(r.secs)
    elseif key == "xp" then return short(r.xp) .. (r.current and (" / " .. short(r.max)) or "")
    elseif key == "rate" then return r.rate and short(r.rate) or W.Colored("dim", "-")
    elseif key == "quest" then return (r.xp > 0 and r.quest > 0) and ("%d%%"):format(math.min(100, math.floor(r.quest / r.xp * 100 + 0.5))) or W.Colored("dim", "-") end
    return ""
  end
  local function levelValue(r, key)
    if key == "quest" then return r.xp > 0 and r.quest / r.xp or 0 end
    if key == "t" then return r.current and math.huge or (r.t or 0) end
    return r[key] or 0
  end

  function api.Refresh()
    db = ns.db
    local o = db.levelingUI
    local list = ns.Leveling.Chars(db)
    local known = o.char == nil
    char.options = { { value = "", label = L.LV_ALL } }
    for _, s in ipairs(list) do
      char.options[#char.options + 1] = { value = s.key, label = ("%s (%s)"):format(s.key, tostring(s.level or "?")) }
      if s.key == o.char then known = true end
    end
    if not known then o.char = nil end
    char:SetValue(o.char or "")
    api.model = { chars = list }
    if o.char then
      chars:Hide(); goal:Hide(); levels:Show(); summary:Show(); back:Show()
      local rows, s = ns.Leveling.Levels(db, o.char), ns.Leveling.Summary(db, o.char)
      api.model.levels, api.model.summary = rows, s
      local text = L.LV_SUMMARY:format(tostring(s.level or "?"), ns.Plural(s.levels, L.LV_ONE_LEVEL, L.LV_MANY_LEVELS), dur(s.total), s.avg and short(s.avg) or "-")
      if s.rate then text = text .. L.LV_SUMMARY_NOW:format(short(s.rate), s.eta and dur(s.eta) or "-") end
      summary:SetText(text)
      levels:Render(rows, nil, levelCell, levelValue, L.LV_EMPTY)
    else
      levels:Hide(); chars:Show(); goal:Show(); summary:Hide(); back:Hide()
      api.model.goal = ns.Leveling.Goal(db)
      goal:Fill(api.model.goal)
      chars:Render(list, nil, charCell, charValue, L.LV_EMPTY)
    end
  end
  api.OnShow = api.Refresh
  api.back = back
  api.chars, api.levels, api.summary, api.char, api.played, api.goal = chars, levels, summary, char, played, goal
  api.Refresh()
  return api
end
