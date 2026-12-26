local ADDON, ns = ...
local W = ns.W or {}; ns.W = W

-- Side menu: sections down the left side of a window instead of tabs below it. A section holds one or more pages;
-- with more than one, their names stand to the right of the section's heading.
--
-- local tabs = W.SideMenu(f, sections, pages, opts)
--   sections = { { key = "gold", label = "Gold", icon = texture, pages = { "summary", "changes" }, bare = true|nil,
--                  bottom = true|nil }, ... }
--     details = { "one" }: pages that belong to the section but are opened from its other pages, so they get no name
--       in the heading row and the menu does not return to them
--     bare: no heading row (the page has its own); bottom: pinned to the foot of the menu
--   pages    as in W.Tabs; `label` is the name in the heading row. A section without any built page is left out.
--   opts.db, opts.onShow   as in W.Tabs; opts.width (164); opts.footer = room kept free under the pages (0)
-- Returns the W.Tabs object (Show, Current, Page, Refresh, Has) with
--   tabs.menu (the panel), tabs.area, tabs.heading, tabs.nav[sectionKey], tabs.subs[pageKey]
--   tabs:Section() the shown section's key, tabs:SetBadge(sectionKey, n) a count in the menu (nil or 0 hides it)
--
-- Colours come from the theme's roles (left, rowSelected, title, text, muted, warn), so every theme and every flat
-- suite theme colours the menu. A skin can add its own touch with a "nav" painter (Skin.lua).

local ROW_H, ROW_GAP, PAD, HEAD_H = 44, 2, 8, 34

local function rgb(c) return c[1], c[2], c[3] end

local function navButton(menu, s, onClick)
  local b = CreateFrame("Button", nil, menu)
  b:SetHeight(ROW_H)
  b.bg = b:CreateTexture(nil, "BACKGROUND")
  b.bg:SetAllPoints()
  b.mark = b:CreateTexture(nil, "ARTWORK")           -- the bar at the left edge: the choice is not shown by colour alone
  b.mark:SetPoint("TOPLEFT"); b.mark:SetPoint("BOTTOMLEFT")
  b.mark:SetWidth(3)
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetSize(22, 22)
  b.icon:SetPoint("LEFT", 12, 0)
  b.icon:SetTexture(s.icon)
  b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  b.pill = b:CreateTexture(nil, "ARTWORK")
  b.pill:SetSize(22, 16)
  b.pill:SetPoint("RIGHT", -10, 0)
  b.count = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  b.count:SetPoint("CENTER", b.pill, "CENTER", 0, 0)
  b.text = W.Label(b, s.label, "GameFontNormal", "text")
  b.text:SetWordWrap(false)
  function b:Restyle()
    local t = W.Theme()
    local sel = t.rowSelected
    self.bg:SetColorTexture(sel[1], sel[2], sel[3], self.on and (sel[4] or 1) or self.over and 0.45 or 0)
    self.mark:SetShown(self.on and true or false)
    self.mark:SetColorTexture(rgb(t.title))
    self.icon:SetAlpha((self.on or self.over) and 1 or 0.8)
    self.text.role = self.on and "title" or "text"
    W.Color(self.text, self.text.role)
    self.pill:SetColorTexture(rgb(t.warn))
    self.count:SetTextColor(0.08, 0.06, 0.03)
    if self.onRestyle then self:onRestyle(t) end
  end
  function b:SetBadge(n)
    n = tonumber(n) or 0
    self.badge = n > 0 and n or nil
    self.pill:SetShown(n > 0)
    self.count:SetText(n > 99 and "99+" or n > 0 and tostring(n) or "")
    self.pill:SetWidth(n > 99 and 30 or 22)
    self.text:ClearAllPoints()                       -- the label has the whole row when there is no count
    self.text:SetPoint("LEFT", self.icon, "RIGHT", 10, 0)
    if n > 0 then self.text:SetPoint("RIGHT", self.pill, "LEFT", -4, 0) else self.text:SetPoint("RIGHT", self, "RIGHT", -4, 0) end
  end
  b:SetScript("OnEnter", function(self) self.over = true; self:Restyle() end)
  b:SetScript("OnLeave", function(self) self.over = false; self:Restyle() end)
  b:SetScript("OnClick", onClick)
  b:SetBadge(0)
  b:Restyle()
  W.Register(b, "restyle")
  return b
end

local function subButton(parent, label, onClick)
  local b = CreateFrame("Button", nil, parent)
  b:SetHeight(26)
  b.text = W.Label(b, label, "GameFontNormal", "muted", "CENTER")
  b.text:SetPoint("CENTER")
  b.line = b:CreateTexture(nil, "ARTWORK")
  b.line:SetPoint("BOTTOMLEFT"); b.line:SetPoint("BOTTOMRIGHT")
  b.line:SetHeight(2)
  function b:Fit() self:SetWidth(math.max(24, math.ceil(self.text:GetStringWidth() or 0)) + 8) end
  function b:Restyle()
    self.line:SetShown(self.on and true or false)
    self.line:SetColorTexture(rgb(W.ThemeColor("title")))
    self.text.role = self.on and "title" or self.over and "text" or "muted"
    W.Color(self.text, self.text.role)
    if self.onRestyle then self:onRestyle(W.Theme()) end
  end
  b:SetScript("OnEnter", function(self) self.over = true; self:Restyle() end)
  b:SetScript("OnLeave", function(self) self.over = false; self:Restyle() end)
  b:SetScript("OnClick", onClick)
  b:Fit()
  b:Restyle()
  W.Register(b, "restyle")
  return b
end

-- The same name-with-a-line button for a choice inside a page: set b.on and call b:Restyle().
W.SubButton = subButton

function W.SideMenu(f, sections, pages, opts)
  opts = opts or {}
  local width, footer = opts.width or 164, opts.footer or 0
  local menu = W.Panel(f.content, "left", 10, 2)
  menu:SetPoint("TOPLEFT", PAD, -PAD)
  menu:SetPoint("BOTTOMLEFT", PAD, PAD)
  menu:SetWidth(width)
  local area = CreateFrame("Frame", nil, f.content)
  area:SetPoint("TOPLEFT", menu, "TOPRIGHT", 14, -4)
  area:SetPoint("BOTTOMRIGHT", f.content, "BOTTOMRIGHT", -14, 14)

  local heading = W.Label(area, "", "GameFontNormalLarge", "title")
  heading:SetPoint("TOPLEFT", 2, -6)
  W.Shadow(heading)
  local rule = W.GoldLine(area, 0.4)
  rule:SetPoint("TOPLEFT", 0, -HEAD_H); rule:SetPoint("TOPRIGHT", 0, -HEAD_H)

  local labels, sectionOf, shown = {}, {}, {}
  for _, p in ipairs(pages) do labels[p.key] = p.label end
  for _, s in ipairs(sections) do
    local own = {}
    for _, key in ipairs(s.pages) do
      if labels[key] then own[#own + 1] = key end
    end
    if #own > 0 then
      local sec = { key = s.key, label = s.label, icon = s.icon, bare = s.bare, bottom = s.bottom, pages = own, last = own[1] }
      shown[#shown + 1] = sec
      for _, key in ipairs(own) do sectionOf[key] = sec end
      for _, key in ipairs(s.details or {}) do sectionOf[key] = sec; sec.detail = sec.detail or {}; sec.detail[key] = true end
    end
  end

  local tabs
  local function paint()
    local key = tabs.current
    local sec = sectionOf[key]
    if sec and not (sec.detail and sec.detail[key]) then sec.last = key end
    for _, s in ipairs(shown) do
      local b = tabs.nav[s.key]
      b.on = s == sec
      b:Restyle()
    end
    local row = sec and not sec.bare
    heading:SetShown(row and true or false); rule:SetShown(row and true or false)
    heading:SetText(sec and sec.label or "")
    for page, b in pairs(tabs.subs) do
      b.on = page == key
      b:SetShown(row and sectionOf[page] == sec or false)
      b:Fit()                                        -- the font can have changed since it was made
      b:Restyle()
    end
  end

  tabs = W.Tabs(f, pages, {
    db = opts.db, area = area, buttons = false,
    place = function(page, key)
      local sec = sectionOf[key]
      page:SetPoint("TOPLEFT", area, "TOPLEFT", 0, (sec and sec.bare) and 0 or -(HEAD_H + 8))
      page:SetPoint("BOTTOMRIGHT", area, "BOTTOMRIGHT", 0, footer)
    end,
    onShow = function(key)
      paint()
      if opts.onShow then opts.onShow(key) end
    end,
  })
  tabs.menu, tabs.area, tabs.heading, tabs.nav, tabs.subs, tabs.sections = menu, area, heading, {}, {}, shown

  local top, bottom = 0, 0
  for _, s in ipairs(shown) do
    local b = navButton(menu, s, function()
      if PlaySound then PlaySound(SOUNDKIT and SOUNDKIT.IG_CHARACTER_INFO_TAB or 841) end
      tabs:Show(s.last)
    end)
    if s.bottom then
      b:SetPoint("BOTTOMLEFT", 6, 8 + bottom * (ROW_H + ROW_GAP)); b:SetPoint("BOTTOMRIGHT", -6, 8 + bottom * (ROW_H + ROW_GAP))
      bottom = bottom + 1
    else
      b:SetPoint("TOPLEFT", 6, -8 - top * (ROW_H + ROW_GAP)); b:SetPoint("TOPRIGHT", -6, -8 - top * (ROW_H + ROW_GAP))
      top = top + 1
    end
    tabs.nav[s.key] = b
    if #s.pages > 1 and not s.bare then
      local right
      for i = #s.pages, 1, -1 do
        local key = s.pages[i]
        local sb = subButton(area, labels[key], function() tabs:Show(key) end)
        if right then sb:SetPoint("BOTTOMRIGHT", right, "BOTTOMLEFT", -14, 0) else sb:SetPoint("BOTTOMRIGHT", area, "TOPRIGHT", 0, -HEAD_H) end
        tabs.subs[key], right = sb, sb
      end
    end
  end

  function tabs:Section() local s = sectionOf[self.current or ""]; return s and s.key end
  function tabs:SetBadge(section, n) if self.nav[section] then self.nav[section]:SetBadge(n) end end
  if W.Skin then W.Skin("nav", tabs) end
  return tabs
end
