local ADDON, ns = ...
local W = ns.W or {}; ns.W = W

-- Extra tab in a Blizzard frame that uses PanelTemplates (MailFrame, FriendsFrame ...). The tab is added after the
-- existing ones (<Name>Tab1..n, or frame.Tabs) with the same template as Blizzard's, and a panel covers opts.inset
-- (the inset frame, e.g. "MailFrameInset") or the frame below opts.top. A click on the tab: PanelTemplates_SetTab,
-- the frame's activeSubFrame is hidden (MailFrame does the same with its pages), the panel is shown and opts.onSelect(frame, panel)
-- may set the title and so on. Blizzard's own tabs handle the rest: opts.tabClick (a global function name, e.g.
-- "MailFrameTab_OnClick") is hooked so the panel is hidden when another tab is selected, and the frame's OnHide hides it too.
-- build(panel, frame) runs the first time the panel is shown. The attach runs under pcall; opts.onError(msg, handle)
-- is told why if something is missing (handle.stage, handle.template, handle.error).
--
-- W.FrameTab(frameName, label, build, opts)
--   opts.addon / opts.events   as W.WhenFrame (the frame may appear later)
--   opts.inset                 global name of the inset frame the panel covers (opts.left/top/right/bottom = 4 px margin)
--                              without inset: the panel covers the frame below opts.top (60)
--   opts.tabClick              global function name for Blizzard's tab click (hooked: another tab -> the panel is hidden)
--   opts.gap                   x distance to the previous tab (-8, like MailFrame)
--   opts.template              tab template (PanelTabButtonTemplate; fallbacks CharacterFrameTabButtonTemplate, W.TabButton)
--   opts.onSelect(frame, panel), opts.onShow(panel), opts.onHide(panel), opts.onReady(handle), opts.onError(msg, handle)
-- Returns handle: tab, panel, index, frame, stage, template, error; handle:Select(), handle:IsSelected().
function W.FrameTab(frameName, label, build, opts)
  opts = opts or {}
  local handle = { label = label, stage = "waiting for " .. frameName }

  local function tabAt(frame, i)
    if type(frame.Tabs) == "table" and frame.Tabs[i] then return frame.Tabs[i] end
    return _G[frameName .. "Tab" .. i]
  end

  local function attach(frame)
    handle.stage = frameName .. " found"
    local count = 0
    while tabAt(frame, count + 1) do count = count + 1 end
    if count == 0 then
      handle.error = frameName .. " has no tabs (" .. frameName .. "Tab1 or frame.Tabs)"
      return
    end
    local index = count + 1
    local tabName = frameName .. "Tab" .. index

    -- the tab: Blizzard's template (the same look as its neighbours), otherwise our own button
    local tab
    for _, template in ipairs({ opts.template or "PanelTabButtonTemplate", "PanelTabButtonTemplate", "CharacterFrameTabButtonTemplate" }) do
      local ok = pcall(function() tab = CreateFrame("Button", tabName, frame, template) end)
      if ok and tab then handle.template = template; break end
      tab = nil
    end
    if tab then
      tab.blizzard = true
      tab:SetText(label)
    else
      tab = W.TabButton(frame, label, 96, 26)
      tab.text:ClearAllPoints(); tab.text:SetPoint("CENTER"); tab.text:SetJustifyH("CENTER")
      handle.template = "W.TabButton"
    end
    tab:SetID(index)
    tab:SetPoint("LEFT", tabAt(frame, count), "RIGHT", opts.gap or -8, 0)
    -- the template may have put the button into frame.Tabs by itself (parentArray); insert it only if it is missing
    if type(frame.Tabs) == "table" then
      local found
      for _, t in ipairs(frame.Tabs) do if t == tab then found = true end end
      if not found then table.insert(frame.Tabs, tab) end
    end
    if PanelTemplates_SetNumTabs then pcall(PanelTemplates_SetNumTabs, frame, index) end
    if tab.blizzard and PanelTemplates_TabResize then pcall(PanelTemplates_TabResize, tab, 0, nil, nil, frame.maxTabWidth) end
    if tab.blizzard and PanelTemplates_DeselectTab then pcall(PanelTemplates_DeselectTab, tab) end

    -- the panel
    local panel = CreateFrame("Frame", nil, frame)
    local function place()
      local inset = opts.inset and _G[opts.inset]
      panel:ClearAllPoints()
      if inset then
        panel:SetPoint("TOPLEFT", inset, "TOPLEFT", opts.left or 4, -(opts.top or 4))
        panel:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", opts.right or -4, opts.bottom or 4)
        if inset.GetFrameLevel then panel:SetFrameLevel((inset:GetFrameLevel() or 0) + 5) end
      else
        panel:SetPoint("TOPLEFT", frame, "TOPLEFT", opts.left or 0, -(opts.top or 60))
        panel:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", opts.right or 0, opts.bottom or 0)
      end
    end
    place()
    panel:Hide()
    -- MailFrame calls these on its activeSubFrame in gamepad mode
    panel.FocusGamepad = function() end
    panel.UnfocusGamepad = function() end

    function handle:Select()
      if PanelTemplates_SetTab then pcall(PanelTemplates_SetTab, frame, index) end
      local active = frame.activeSubFrame
      if active and active ~= panel and active.Hide then pcall(active.Hide, active) end
      frame.activeSubFrame = panel
      place()
      panel:Show()
      if opts.onSelect then opts.onSelect(frame, panel) end
    end
    function handle:IsSelected() return panel:IsShown() end
    tab:SetScript("OnClick", function()
      if PlaySound then PlaySound(SOUNDKIT and SOUNDKIT.IG_CHARACTER_INFO_TAB or 841) end
      handle:Select()
    end)

    if opts.tabClick and hooksecurefunc and type(_G[opts.tabClick]) == "function" then
      hooksecurefunc(opts.tabClick, function(self, id)
        if id == nil and type(self) == "table" and self.GetID then id = self:GetID() end
        if id ~= index then panel:Hide() end
      end)
    end
    frame:HookScript("OnHide", function() panel:Hide() end)
    panel:SetScript("OnShow", function(self)
      if not self.built then
        self.built = true
        place()
        build(self, frame)
      end
      if opts.onShow then opts.onShow(self) end
    end)
    panel:SetScript("OnHide", function(self) if opts.onHide then opts.onHide(self) end end)
    handle.tab, handle.panel, handle.index, handle.frame = tab, panel, index, frame
    handle.stage = "attached as tab " .. index
  end

  W.WhenFrame(frameName, function(frame)
    if handle.tab then return end
    local ok, err = pcall(attach, frame)
    if not ok then
      handle.error = tostring(err)
      handle.stage = "attach failed"
    end
    if handle.error then
      if opts.onError then opts.onError(handle.error, handle) end
    elseif handle.tab and opts.onReady then
      opts.onReady(handle)
    end
  end, { addon = opts.addon, events = opts.events })
  return handle
end

-- Third tab in the mailbox, after Inbox and Send Mail (Blizzard_MailFrame in retail 12.x / Forever): the panel covers
-- MailFrameInset, and when the tab is selected the frame gets the title (opts.title or label), the button bar is hidden and the inset is placed
-- as on Inbox (TOPLEFT 4, -58). opts: title, onSelect, onShow, onHide, onReady, onError. Returns the W.FrameTab handle.
function W.MailTab(label, build, opts)
  opts = opts or {}
  return W.FrameTab("MailFrame", label, build, {
    inset = "MailFrameInset", tabClick = "MailFrameTab_OnClick", gap = -8, events = { "MAIL_SHOW" },
    onSelect = function(mf, panel)
      if mf.SetTitle then pcall(mf.SetTitle, mf, opts.title or label) end
      if ButtonFrameTemplate_HideButtonBar then pcall(ButtonFrameTemplate_HideButtonBar, mf) end
      local inset = _G.MailFrameInset
      if inset then pcall(inset.SetPoint, inset, "TOPLEFT", 4, -58) end
      if SetSendMailShowing then pcall(SetSendMailShowing, false) end
      if opts.onSelect then opts.onSelect(mf, panel) end
    end,
    onShow = opts.onShow, onHide = opts.onHide, onReady = opts.onReady, onError = opts.onError,
  })
end
