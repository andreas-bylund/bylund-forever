local ADDON, ns = ...
-- Avsnittet "Settings", utom Accounts (UI\Sync.lua). Allt sparas i db direkt, ingen spara-knapp.
--   General    kontots namn, utseendet, vad som visas, vilka sidor som finns
--   Reminders  post som går ut, cooldowns och rested: chattrad, ljud, pop-up
--   Data       import från andra addons (bara när de är påslagna), felsökning, ta bort allt
local W, L = ns.W, ns.L
local UI_Settings = {}
ns.UI_Settings = UI_Settings

local RIGHT = 440      -- högra spaltens kant

-- En spalt som fylls uppifrån: col.head(text), col.text(text), col.check(...), col.row(höjd) -> y.
local function column(page, x, width)
  local col = { y = -4 }
  function col.row(h) local at = col.y; col.y = at - h; return at end
  function col.gap(h) col.y = col.y - h end
  function col.place(o, h, dx) o:SetPoint("TOPLEFT", page, "TOPLEFT", x + (dx or 0), col.row(h)) return o end
  function col.head(text)
    local l = W.Label(page, text, "GameFontNormal", "title")
    return col.place(l, 24, 4)
  end
  function col.text(text, h, role)
    local l = W.Label(page, text, "GameFontHighlightSmall", role or "muted")
    l:SetWidth(width); l:SetJustifyH("LEFT")
    return col.place(l, h or 20, 4)
  end
  function col.check(label, value, onChange, tip) return col.place(W.Checkbox(page, label, value, onChange, tip), 27) end
  function col.button(label, w, onClick, tip)
    local b = W.GoldButton(page, label, w, 22, onClick)
    if tip then W.Tooltip(b, label, tip) end
    return col.place(b, 30, 2)
  end
  -- etikett med en lista eller ruta till höger om den
  function col.field(label, make)
    local l = col.place(W.Label(page, label, "GameFontHighlight", "text"), 32, 4)
    local o = make()
    o:SetPoint("LEFT", l, "RIGHT", 10, 0)
    return o, l
  end
  return col
end

-- ---------------------------------------------------------------- General
function UI_Settings.Build(page)
  local api = {}
  local db = ns.db
  local left, right = column(page, 0, 400), column(page, RIGHT, 380)

  local account = left.field(L.SET_ACCOUNT, function() return W.TextBox(page, 170, L.SET_ACCOUNT_HINT, nil, 24) end)
  account:SetScript("OnEnterPressed", function() ns.SetAccountLabel(account:GetText()); account:ClearFocus() end)
  account:HookScript("OnEditFocusLost", function() ns.SetAccountLabel(account:GetText()) end)
  W.Tooltip(account, L.SET_ACCOUNT, L.SET_ACCOUNT_TIP)

  local options = {}
  for _, key in ipairs(W.THEME_ORDER) do options[#options + 1] = { value = key, label = key:sub(1, 1):upper() .. key:sub(2) } end
  local theme, themeL = left.field(L.SET_THEME, function()
    return W.Select(page, 150, options, db.theme, function(v) db.theme = v; W.ApplyTheme(v) end)
  end)
  -- med Naowh Forever eller EllesmereUI styr dess utseende: väljaren visar det (valet sparas ändå i db.theme)
  local skinNote = W.Label(page, "", "GameFontHighlightSmall", "dim")
  skinNote:SetPoint("LEFT", themeL, "RIGHT", 10, 0)
  skinNote:SetWidth(330); skinNote:SetJustifyH("LEFT")
  skinNote:Hide()
  W.OnSkin(function(name)
    theme:Hide()
    skinNote:SetText(name == "naowh" and L.SET_THEME_NAOWH or L.SET_THEME_EUI)
    skinNote:Show()
  end)

  left.gap(8)
  left.head(L.SET_SHOW)
  local itemTip = left.check(L.SET_ITEMTIP, db.settings.itemTip, function(v) db.settings.itemTip = v end, L.SET_ITEMTIP_TIP)
  local craftTip = left.check(L.SET_CRAFTTIP, db.settings.craftTip, function(v) db.settings.craftTip = v end, L.SET_CRAFTTIP_TIP)
  local guide = left.check(L.SET_GUIDE, not db.guide.hidden, function(v) db.guide.hidden = not v; ns:Fire("DataChanged") end, L.SET_GUIDE_TIP)
  local mm = left.check(L.SET_MINIMAP, not db.minimap.hide, function(v)
    if ns.minimap then if v then ns.minimap:Show() else ns.minimap:Hide() end else db.minimap.hide = not v end
  end)
  local ML = ns.CD.L
  local ahCut = left.check(ML.SET_AHCUT, ns.CD.db.settings.ahCut, function(v) ns.CD.db.settings.ahCut = v; ns:Fire("DataChanged") end, ML.SET_AHCUT_TIP)
  left.gap(8)
  local resetWin = left.button(L.SET_RESET_WINDOW, 180, function() if ns.UI.frame then ns.UI.frame:ResetPosition() end end)

  -- sidor som går att stänga av
  right.head(L.SET_TABS)
  right.text(L.SET_TABS_TEXT, 34)
  local tabChecks = {}
  for _, p in ipairs(ns.UI.pages) do
    for _, key in ipairs(ns.UI.OPTIONAL) do
      if key == p.key then
        tabChecks[key] = right.check(ns.UI.PageName(key), ns.UI.TabOn(key), function(v)
          ns.db.tabsOff[key] = (not v) or nil
          W.Confirm(L.SET_TABS_RELOAD, function() if ReloadUI then ReloadUI() end end)
        end, L.SET_TABS_TIP)
      end
    end
  end

  api.checks = { minimap = mm, itemTip = itemTip, craftTip = craftTip, guide = guide, ahCut = ahCut }
  api.buttons = { resetWin = resetWin }
  api.account, api.tabs = account, tabChecks
  function api.Refresh()
    db = ns.db
    mm:SetValue(not db.minimap.hide); itemTip:SetValue(db.settings.itemTip); craftTip:SetValue(db.settings.craftTip); guide:SetValue(not db.guide.hidden)
    ahCut:SetValue(ns.CD.db.settings.ahCut); theme:SetValue(db.theme)
    for key, cb in pairs(tabChecks) do cb:SetValue(ns.UI.TabOn(key)) end
    if not (account.HasFocus and account:HasFocus()) then account:SetValue(db.account.label or "") end
  end
  api.OnShow = api.Refresh
  api.Refresh()
  return api
end

-- ---------------------------------------------------------------- Reminders
function UI_Settings.BuildReminders(page)
  local api = { modules = {} }
  local db = ns.db
  local top = column(page, 0, 700)
  top.head(L.SET_WINDOW)
  top.text(L.SET_WINDOW_TEXT, 20)
  local test = top.button(L.SET_WINDOW_SHOW, 110, function() ns.Away.Popup(true) end)
  top.gap(10)
  top.head(L.SET_MAIL)
  local mailWarn = top.check(L.SET_MAILWARN, db.settings.mailWarn, function(v) db.settings.mailWarn = v end, L.SET_MAILWARN_TIP)
  local mailPopup = top.check(L.SET_MAILPOPUP, db.settings.mailPopup, function(v) db.settings.mailPopup = v; ns:Fire("DataChanged") end,
    L.SET_MAILPOPUP_TIP)
  top.gap(12)

  -- en spalt per modul (texterna är modulernas egna)
  local notes = {}
  local function module(m, title, x, choice)
    local ML, set = m.L, m.db.settings
    local col = column(page, x, 380)
    col.y = top.y
    col.head(title)
    local list = {}
    local function check(key, label, tip)
      list[key] = col.check(label, set[key], function(v) m.db.settings[key] = v; ns:Fire("DataChanged") end, tip)
    end
    check("alerts", ML.SET_ALERTS, ML.SET_ALERTS_TIP)
    check("sound", ML.SET_SOUND)
    check("popup", ML.SET_POPUP, ML.SET_POPUP_TIP)
    col.gap(4)
    local sel = col.field(choice.label, function()
      return W.Select(page, 150, choice.options, set[choice.key], function(v) m.db.settings[choice.key] = v; ns:Fire("DataChanged") end)
    end)
    sel.key = choice.key
    col.gap(4)
    notes[m.tag] = col.text(L.SET_OLD_ACTIVE:format(m.opts.oldAddon), 30, "warn")
    api.modules[m.tag] = { checks = list, select = sel, m = m }
  end
  local CL, RL, hours = ns.CD.L, ns.RS.L, {}
  for _, h in ipairs(ns.RS.Alerts.WARN_CHOICES) do hours[#hours + 1] = { value = h, label = h == 0 and RL.WARN_0 or RL.WARN_HOURS:format(h) } end
  module(ns.CD, L.SET_CD, 0, { key = "popupScope", label = CL.SET_POPUP_SCOPE, options = { { value = "all", label = CL.SCOPE_ALL },
    { value = "account", label = CL.SCOPE_ACCOUNT }, { value = "character", label = CL.SCOPE_CHARACTER } } })
  module(ns.RS, L.SET_RESTED, RIGHT, { key = "warnHours", label = RL.SET_WARN, options = hours })

  api.checks = { mailWarn = mailWarn, mailPopup = mailPopup }
  api.test = test
  function api.Refresh()
    mailWarn:SetValue(ns.db.settings.mailWarn); mailPopup:SetValue(ns.db.settings.mailPopup)
    for tag, mc in pairs(api.modules) do
      for key, cb in pairs(mc.checks) do cb:SetValue(mc.m.db.settings[key]) end
      mc.select:SetValue(mc.m.db.settings[mc.select.key])
      notes[tag]:SetShown(mc.m.OldLoaded())
    end
  end
  api.OnShow = api.Refresh
  api.Refresh()
  return api
end

-- ---------------------------------------------------------------- Data
local function importOld()
  local src, n = ns.Import.Identity(ns.db, true)
  local got = false
  for source, count in pairs(ns.Import.Data(ns.db, true)) do
    got = true
    ns.Print(L.IMPORT_DATA:format(count, (source:gsub("DB$", ""))))
  end
  if src then
    ns.db.accounts[ns.db.account.id].label = ns.db.account.label
    ns.UpdatePlayer()
    ns.Print(L.IMPORT_DONE:format(src, ns.AccountLabel(ns.db.account.id), n))
    ns:Fire("DataChanged"); ns:Fire("SyncChanged")
  elseif got then ns:Fire("DataChanged")
  else ns.Print(L.IMPORT_NONE) end
end
local function importProfiteer()
  local r = ns.ImportProfiteer.Run(ns.db, ns.Now())
  if not r then ns.Print(L.IMPORT_FP_NONE) return end
  if r.chars == 0 then ns.Print(L.IMPORT_FP_ALREADY:format(r.already)) return end
  ns.Print(L.IMPORT_FP_DONE:format(r.tx, r.gold, r.chars))
  if r.skipped > 0 then ns.Print(L.IMPORT_FP_SKIPPED:format(r.skipped)) end
  ns:Fire("DataChanged")
end

function UI_Settings.BuildData(page)
  local api = {}
  local col = column(page, 0, 700)
  col.head(L.SET_DATA)
  local info = col.text("", 20, "text")
  col.text(L.SET_DATA_TEXT, 34)

  col.gap(8)
  col.head(L.SET_IMPORT_HEAD)
  local text = col.text("", 24)
  local import = W.GoldButton(page, L.SET_IMPORT, 200, 22, importOld)
  W.Tooltip(import, L.SET_IMPORT, L.SET_IMPORT_TIP)
  col.place(import, 34, 2)
  local importFP = W.GoldButton(page, L.SET_IMPORT_FP, 200, 22, importProfiteer)
  W.Tooltip(importFP, L.SET_IMPORT_FP, L.SET_IMPORT_FP_TIP)

  col.gap(8)
  col.head(L.SET_HELP)
  local debug = col.check(L.SET_DEBUG, ns.db.settings.debug, function(v) ns.db.settings.debug = v; ns:Fire("SyncChanged") end, L.SET_DEBUG_TIP)

  col.gap(16)
  col.head(L.SET_DELETE)
  col.text(L.SET_DELETE_TEXT, 24)
  local resetAll = col.button(L.SET_RESET_ALL, 200, function() W.Confirm(L.CONFIRM_RESET_ALL, function() ns.ResetDB() end) end)

  api.checks = { debug = debug }
  api.buttons = { resetAll = resetAll, import = import, importFP = importFP }
  api.info = info
  function api.Refresh()
    local db = ns.db
    debug:SetValue(db.settings.debug)
    local chars, accounts = ns.Counts()
    info:SetText(L.SET_INFO:format(ns.Plural(chars, L.CHARACTER, L.CHARACTERS), ns.Plural(accounts, L.ACCOUNT, L.ACCOUNTS), ns.VERSION)
      .. (db.settings.debug and ("   |   account id " .. tostring(db.account.id)) or ""))
    -- knapparna finns bara när det finns något att hämta: de flesta har aldrig haft de här addonerna
    local old = type(CraftCooldownsDB) == "table" or type(RestedAltsDB) == "table"
    local fp = type(ForeverProfiteerDB) == "table"
    import:SetShown(old); importFP:SetShown(fp)
    importFP:ClearAllPoints()
    if old then importFP:SetPoint("LEFT", import, "RIGHT", 8, 0) else importFP:SetPoint("TOPLEFT", import, "TOPLEFT", 0, 0) end
    text:SetText((old or fp) and L.SET_IMPORT_TEXT or L.SET_IMPORT_NOTHING)
  end
  api.OnShow = api.Refresh
  api.Refresh()
  return api
end
