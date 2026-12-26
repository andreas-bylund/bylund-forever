local ADDON, ns = ...
local W = ns.W or {}; ns.W = W

-- Docking to Blizzard's frames: buttons below a frame (like AHTradingView's buttons below the Auction House), a window
-- that opens and hides with a Blizzard frame (like ProfPath's guide with the profession window), and a fourth tab in the
-- Auction House (the recipe from 2026-10-16, Blizzard_AuctionHouseUI in retail 12.x).

-- Runs fn(frame) once the global frame exists. Ways in: directly if it exists; opts.addon loads a
-- load-on-demand addon (C_AddOns.LoadAddOn) and tries again; otherwise we wait for ADDON_LOADED,
-- PLAYER_ENTERING_WORLD and opts.events (e.g. "AUCTION_HOUSE_SHOW"), plus a 1 s ticker as a fallback as long as
-- something is waiting. Returns true when fn ran directly.
local waiting = {}
local watcher, ticker
local function resolveWaiting()
  for i = #waiting, 1, -1 do
    local w = waiting[i]
    local fr = _G[w.name]
    if fr then
      table.remove(waiting, i)
      w.fn(fr)
    end
  end
  if #waiting == 0 and ticker then
    if ticker.Cancel then ticker:Cancel() end
    ticker = nil
  end
end
function W.WhenFrame(name, fn, opts)
  opts = opts or {}
  local f = _G[name]
  if not f and opts.addon and C_AddOns and C_AddOns.LoadAddOn then
    pcall(C_AddOns.LoadAddOn, opts.addon)
    f = _G[name]
  end
  if f then fn(f) return true end
  waiting[#waiting + 1] = { name = name, fn = fn }
  if not watcher then
    watcher = CreateFrame("Frame")
    watcher:SetScript("OnEvent", resolveWaiting)
    W.RegisterEvents(watcher, { "ADDON_LOADED", "PLAYER_ENTERING_WORLD" })
  end
  if opts.events then W.RegisterEvents(watcher, opts.events) end
  if not ticker and C_Timer and C_Timer.NewTicker then
    ticker = C_Timer.NewTicker(1, resolveWaiting)
  end
  return false
end

-- Gold buttons below a Blizzard frame. buttons = { { text, w, onClick, tip }, ... } are laid out from right to left.
-- opts.point ("BOTTOMRIGHT"), opts.x (-10), opts.y (-24), opts.gap (6), opts.h (22). Returns the list of buttons.
function W.AttachBelow(blizzFrame, buttons, opts)
  opts = opts or {}
  local point = opts.point or "BOTTOMRIGHT"
  local toLeft = point:find("RIGHT") ~= nil
  local out = {}
  local prev
  for i, spec in ipairs(buttons) do
    local b = W.GoldButton(blizzFrame, spec.text, spec.w or 90, opts.h or 22, spec.onClick)
    if not prev then
      b:SetPoint(point, blizzFrame, point, opts.x or (toLeft and -10 or 10), opts.y or -24)
    elseif toLeft then
      b:SetPoint("RIGHT", prev, "LEFT", -(opts.gap or 6), 0)
    else
      b:SetPoint("LEFT", prev, "RIGHT", opts.gap or 6, 0)
    end
    if spec.tip then W.Tooltip(b, spec.text, spec.tip) end
    out[i] = b
    prev = b
  end
  return out
end

-- Open and hide a window together with a Blizzard frame. db = { enabled = true } (nil = always on).
-- The close button (window.close) keeps the window closed until the frame opens next time. opts.dock = "RIGHT" | "LEFT" |
-- "BOTTOM" anchors the window next to the frame (opts.gap, default 4); without dock the window keeps its position.
-- Returns c: c:Enable(bool), c:IsEnabled(), c:Place().
function W.AutoOpenWith(blizzFrame, window, db, opts)
  opts = opts or {}
  local c = { frame = blizzFrame, window = window, db = db }
  function c:IsEnabled() return not self.db or self.db.enabled ~= false end
  function c:Enable(on) if self.db then self.db.enabled = on and true or false end end
  function c:Place()
    if not opts.dock then return end
    local gap = opts.gap or 4
    self.window:ClearAllPoints()
    if opts.dock == "LEFT" then
      self.window:SetPoint("TOPRIGHT", self.frame, "TOPLEFT", -gap, 0)
    elseif opts.dock == "BOTTOM" then
      self.window:SetPoint("TOPLEFT", self.frame, "BOTTOMLEFT", 0, -gap)
    else
      self.window:SetPoint("TOPLEFT", self.frame, "TOPRIGHT", gap, 0)
    end
  end
  blizzFrame:HookScript("OnShow", function()
    window.suppressed = nil
    if c:IsEnabled() then c:Place(); window:Show() end
  end)
  blizzFrame:HookScript("OnHide", function() window:Hide() end)
  if window.close then
    window.close:HookScript("OnClick", function() window.suppressed = true end)
  end
  -- the frame is already open (the hook was registered late)
  if blizzFrame:IsShown() and c:IsEnabled() then c:Place(); window:Show() end
  return c
end

-- ---------------------------------------------------------------- Auction House
local AH_TAB_TEMPLATE = "AuctionHouseFrameDisplayModeTabTemplate"

-- Fourth tab in the Auction House. build(panel, ahf) runs the first time the tab is shown; panel is a frame that covers
-- the AH window below the title row (opts.top = 60, opts.left/right/bottom = 0). opts.title = the window title while the tab
-- is selected (default label). opts.onReady(handle), opts.onError(message).
-- Blizzard_AuctionHouseUI is loaded straight away if possible (C_AddOns.LoadAddOn), otherwise we wait for the frame to appear
-- (ADDON_LOADED, AUCTION_HOUSE_SHOW, ticker). Requires that Forever kept the retail lists AuctionHouseFrame.Tabs /
-- tabsForDisplayMode / SetDisplayMode; if they are missing, or the attach throws an error, onError is told why.
-- Returns handle: handle.tab, handle.panel, handle.mode, handle.stage, handle.template, handle.error.
function W.AuctionHouseTab(label, build, opts)
  opts = opts or {}
  local handle = { label = label, stage = "waiting for AuctionHouseFrame" }

  local function attach(ahf)
    handle.stage = "AuctionHouseFrame found"
    if type(ahf.Tabs) ~= "table" or type(ahf.tabsForDisplayMode) ~= "table" or type(ahf.SetDisplayMode) ~= "function" then
      handle.error = "AuctionHouseFrame has no Tabs / tabsForDisplayMode / SetDisplayMode (patched client?)"
      return
    end
    local index = #ahf.Tabs + 1
    local safe = label:gsub("[^%w]", "")
    local key = "BylundUIPanel" .. index .. safe
    local tabName = "AuctionHouseFrameBylundUITab" .. index

    -- the panel covers the content area: the top edge is measured from Blizzard's search row (SearchBar) once the frame is laid out,
    -- otherwise opts.top (60). Measured again on the first show, when the frame certainly has a layout.
    local panel = CreateFrame("Frame", nil, ahf)
    local function place()
      local top = opts.top
      local sb = ahf.SearchBar
      if not top and type(sb) == "table" and sb.GetTop and ahf.GetTop then
        local a, b = ahf:GetTop(), sb:GetTop()
        if a and b and a > b then top = a - b end
      end
      panel:ClearAllPoints()
      panel:SetPoint("TOPLEFT", ahf, "TOPLEFT", opts.left or 0, -(top or 60))
      panel:SetPoint("BOTTOMRIGHT", ahf, "BOTTOMRIGHT", opts.right or 0, opts.bottom or 0)
      panel.top = top or 60
    end
    place()
    panel:Hide()
    local mode = { key }

    -- the tab: Blizzard's own template (a click calls SetDisplayMode through the mixin), otherwise PanelTabButtonTemplate
    local tab
    local ok = pcall(function() tab = CreateFrame("Button", tabName, ahf, AH_TAB_TEMPLATE) end)
    if ok and tab then
      handle.template = AH_TAB_TEMPLATE
    else
      tab = nil
      ok = pcall(function() tab = CreateFrame("Button", tabName, ahf, "PanelTabButtonTemplate") end)
      if not ok or not tab then
        handle.error = "no tab template available (" .. AH_TAB_TEMPLATE .. ", PanelTabButtonTemplate)"
        return
      end
      handle.template = "PanelTabButtonTemplate"
      tab:SetScript("OnClick", function()
        ahf:SetDisplayMode(mode)
        if PlaySound then PlaySound(SOUNDKIT and SOUNDKIT.IG_CHARACTER_INFO_TAB or 841) end
      end)
      tab:SetScript("OnShow", function(self) if PanelTemplates_TabResize then pcall(PanelTemplates_TabResize, self, 4) end end)
    end
    tab:SetText(label)
    tab.displayMode = mode
    -- Blizzard's template puts the button into ahf.Tabs (parentArray) by itself when it is created; the fallback template does not.
    -- Find the tab's actual position, insert it only if it is missing, and anchor to the tab before it.
    local pos
    for i, t in ipairs(ahf.Tabs) do if t == tab then pos = i end end
    if not pos then
      table.insert(ahf.Tabs, tab)
      pos = #ahf.Tabs
    end
    local prev = ahf.Tabs[pos - 1]
    if prev then
      tab:SetPoint("LEFT", prev, "RIGHT", -15, 0)
    else
      tab:SetPoint("BOTTOMLEFT", ahf, "BOTTOMLEFT", 20, -28)
    end

    -- register in Blizzard's lists
    ahf[key] = panel
    tab:SetID(pos)
    ahf.tabsForDisplayMode[mode] = pos
    if PanelTemplates_SetNumTabs then PanelTemplates_SetNumTabs(ahf, #ahf.Tabs) end
    if PanelTemplates_DeselectTab then pcall(PanelTemplates_DeselectTab, tab) end
    -- UpdateTitle only knows tabs 1-3: set the title ourselves when our tab is selected
    if hooksecurefunc and ahf.UpdateTitle and ahf.SetTitle then
      hooksecurefunc(ahf, "UpdateTitle", function(self)
        if self.displayMode == mode then self:SetTitle(opts.title or label) end
      end)
    end
    -- Blizzard only hides the previous mode's frames; after close/open there is no previous mode, so the panel
    -- follows the mode by itself: visible only when our mode is selected, and hidden when the AH closes.
    if hooksecurefunc then
      hooksecurefunc(ahf, "SetDisplayMode", function(self, m) panel:SetShown(m == mode) end)
    end
    ahf:HookScript("OnHide", function() panel:Hide() end)
    panel:SetScript("OnShow", function(self)
      if not self.built then
        self.built = true
        place()
        build(self, ahf)
      end
      if opts.onShow then opts.onShow(self) end
    end)
    handle.tab, handle.panel, handle.mode = tab, panel, mode
    handle.stage = "attached as tab " .. pos
  end

  W.WhenFrame("AuctionHouseFrame", function(ahf)
    if handle.tab then return end
    local ok, err = pcall(attach, ahf)
    if not ok then
      handle.error = tostring(err)
      handle.stage = "attach failed"
    end
    if handle.error then
      if opts.onError then opts.onError(handle.error, handle) end
    elseif handle.tab and opts.onReady then
      opts.onReady(handle)
    end
  end, { addon = "Blizzard_AuctionHouseUI", events = { "AUCTION_HOUSE_SHOW" } })
  return handle
end

-- Diagnostics: what the AH frame looks like in this client. Returns a list of text lines (for a status line or a log).
-- handle = the result of W.AuctionHouseTab, if there is one.
local templateCheck = {}
local function canCreate(template)
  if templateCheck[template] == nil then
    local holder = CreateFrame("Frame")
    holder:Hide()
    local ok, err = pcall(function() CreateFrame("Button", nil, holder, template) end)
    templateCheck[template] = ok and "ok" or ("fails: " .. tostring(err))
  end
  return templateCheck[template]
end
function W.InspectAuctionHouse(handle)
  local lines = {}
  local ahf = _G.AuctionHouseFrame
  local loaded = "unknown"
  if C_AddOns and C_AddOns.IsAddOnLoaded then
    local ok, v = pcall(C_AddOns.IsAddOnLoaded, "Blizzard_AuctionHouseUI")
    if ok then loaded = tostring(v) end
  end
  lines[#lines + 1] = "Blizzard_AuctionHouseUI loaded: " .. loaded
  if not ahf then
    lines[#lines + 1] = "AuctionHouseFrame: nil (open the Auction House, or the frame has another name)"
    lines[#lines + 1] = "AuctionFrame (classic name): " .. tostring(_G.AuctionFrame ~= nil)
  else
    lines[#lines + 1] = ("AuctionHouseFrame: %s, shown %s"):format(tostring(ahf.GetName and ahf:GetName() or "?"), tostring(ahf:IsShown()))
    lines[#lines + 1] = ("Tabs: %s, tabsForDisplayMode: %s, SetDisplayMode: %s, UpdateTitle: %s, SetTitle: %s"):format(
      type(ahf.Tabs) == "table" and tostring(#ahf.Tabs) or type(ahf.Tabs), type(ahf.tabsForDisplayMode), type(ahf.SetDisplayMode), type(ahf.UpdateTitle), type(ahf.SetTitle))
    if type(ahf.Tabs) == "table" then
      local names = {}
      for i, tab in ipairs(ahf.Tabs) do
        local ok, text = pcall(function() return tab:GetText() end)
        names[i] = ("%d=%s%s"):format(i, ok and tostring(text) or "?", tab.displayMode and "" or " (no displayMode)")
      end
      lines[#lines + 1] = "tab buttons: " .. table.concat(names, ", ")
    end
    if type(ahf.displayMode) == "table" then
      lines[#lines + 1] = "current displayMode: " .. table.concat(ahf.displayMode, ", ")
    end
  end
  lines[#lines + 1] = AH_TAB_TEMPLATE .. ": " .. canCreate(AH_TAB_TEMPLATE)
  lines[#lines + 1] = "PanelTabButtonTemplate: " .. canCreate("PanelTabButtonTemplate")
  if handle then
    lines[#lines + 1] = ("our tab: stage \"%s\", template %s, error %s"):format(tostring(handle.stage), tostring(handle.template), tostring(handle.error))
  end
  return lines
end
