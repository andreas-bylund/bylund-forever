local ADDON, ns = ...
-- UI\Shell: fönstret (W.Window + W.SideMenu), statusraden och minimap-tooltipen.
-- Menyn till vänster har sex avsnitt (UI.sections). Ett avsnitt har en eller flera sidor; namnen på dem står till
-- höger om avsnittets rubrik. Sidorna står i ns.UI.pages och har kvar sina gamla nycklar (overview, ledger, history,
-- sync ...), så UI:ShowTab, /ccd, /rested, /bylund sync, db.tab och db.tabsOff fungerar som förut.
-- En sida som inte är byggd än har `soon = "M3"` och visar en rad om när den kommer; en modul byter ut den genom
-- att sätta `build` på sin sida (ns.UI.SetPage).
-- Omritning: modellhändelser samlas (ns.Debounce) och ritar om det som syns.
local W, L = ns.W, ns.L
local UI = {}
ns.UI = UI

UI.pages = {
  { key = "home", label = L.NAV_HOME, build = function(page) return ns.UI_Home.Build(page) end },
  { key = "characters", label = L.PAGE_EVERYONE, build = function(page) return ns.UI_Characters.Build(page) end },
  { key = "character", label = L.CH_NAME, build = function(page) return ns.UI_Character.Build(page) end },
  { key = "rested", label = L.PAGE_RESTED, soon = "M2" },
  { key = "leveling", label = L.PAGE_LEVELING, build = function(page) return ns.UI_Leveling.Build(page) end },
  { key = "overview", label = L.PAGE_SUMMARY, build = function(page) return ns.UI_Overview.Build(page) end },
  { key = "ledger", label = L.PAGE_CHANGES, build = function(page) return ns.UI_Ledger.Build(page) end },
  { key = "byitem", label = L.PAGE_BYITEM, build = function(page) return ns.UI_Ledger.Build(page, true) end },
  { key = "items", label = L.PAGE_OWN, build = function(page) return ns.UI_Items.Build(page) end },
  { key = "history", label = L.PAGE_GATHERED, build = function(page) return ns.UI_History.Build(page) end },
  { key = "cooldowns", label = L.PAGE_COOLDOWNS, soon = "M2" },
  { key = "recipes", label = L.PAGE_RECIPES, build = function(page) return ns.UI_Recipes.Build(page) end },
  { key = "settings", label = L.PAGE_GENERAL, build = function(page) return ns.UI_Settings.Build(page) end },
  { key = "reminders", label = L.PAGE_REMINDERS, build = function(page) return ns.UI_Settings.BuildReminders(page) end },
  { key = "data", label = L.PAGE_DATA, build = function(page) return ns.UI_Settings.BuildData(page) end },
  { key = "sync", label = L.PAGE_ACCOUNTS, build = function(page) return ns.UI_Sync.Build(page) end },
}

local ICON = "Interface\\Icons\\"
UI.sections = {
  { key = "home", label = L.NAV_HOME, icon = ICON .. "INV_Misc_Rune_01", pages = { "home" }, bare = true },
  { key = "characters", label = L.NAV_CHARACTERS, icon = ICON .. "INV_Misc_Head_Human_01", pages = { "characters", "rested", "leveling" }, details = { "character" } },
  { key = "gold", label = L.NAV_GOLD, icon = ICON .. "INV_Misc_Coin_02", pages = { "overview", "ledger", "byitem" } },
  { key = "items", label = L.NAV_ITEMS, icon = ICON .. "INV_Misc_Bag_08", pages = { "items", "history" } },
  { key = "crafting", label = L.NAV_CRAFTING, icon = ICON .. "Trade_BlackSmithing", pages = { "cooldowns", "recipes" } },
  { key = "settings", label = L.NAV_SETTINGS, icon = ICON .. "INV_Misc_Gear_01", pages = { "settings", "reminders", "sync", "data" }, bottom = true },
}

-- Sidor som går att stänga av under Settings (db.tabsOff). Home, guldets Summary, Accounts och Settings finns alltid.
UI.OPTIONAL = { "items", "ledger", "characters", "cooldowns", "recipes", "rested", "leveling", "history" }
function UI.TabOn(key)
  if key == "byitem" then key = "ledger" end   -- samma data: följer "Every change"
  local off = ns.db and ns.db.tabsOff
  return not (off and off[key])
end

-- "Characters: Rested XP", eller bara avsnittets namn när det har en enda sida.
function UI.PageName(key)
  for _, s in ipairs(UI.sections) do
    for _, k in ipairs(s.pages) do
      if k == key then
        if #s.pages == 1 then return s.label end
        for _, p in ipairs(UI.pages) do if p.key == key then return s.label .. ": " .. p.label end end
      end
    end
  end
  return key
end

-- En modul tar över sin flik (före PLAYER_LOGIN, då fönstret byggs).
function UI.SetPage(key, build)
  for _, p in ipairs(UI.pages) do
    if p.key == key then p.build, p.soon = build, nil end
  end
end

local function soonPage(p)
  return function(page)
    local title = W.Label(page, L.SOON_TITLE:format(p.label), "GameFontNormalLarge", "title", "CENTER")
    title:SetPoint("TOPLEFT", 20, -60); title:SetPoint("TOPRIGHT", -20, -60)
    local text = W.Label(page, L.SOON_TEXT:format(p.soon), "GameFontHighlight", "muted", "CENTER")
    text:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -10); text:SetPoint("TOPRIGHT", title, "BOTTOMRIGHT", 0, -10)
    return { title = title, text = text }
  end
end

function UI:Build()
  if self.frame then return end
  local db = ns.db
  local pages = {}
  for _, p in ipairs(UI.pages) do   -- en avstängd sida byggs inte alls (ändras vid nästa omladdning)
    if UI.TabOn(p.key) then pages[#pages + 1] = { key = p.key, label = p.label, build = p.build or soonPage(p) } end
  end
  local f = W.Window(ADDON .. "Frame", L.TITLE, ns.WINDOW_W, ns.WINDOW_H, {
    db = db.window, resizable = true, minSize = { 1052, 560 }, version = ns.VERSION,
    onResize = function() if UI.tabs then UI.tabs:Refresh() end end,
  })
  self.frame = f
  self.tabs = W.SideMenu(f, UI.sections, pages, { db = db, footer = 20 })
  f.status = W.Label(self.tabs.area, "", "GameFontHighlightSmall", "dim")   -- raden längst ner, under sidan
  f.status:SetPoint("BOTTOMLEFT", 2, 0)
  f.status:SetPoint("BOTTOMRIGHT", -2, 0)
  f.status:SetWordWrap(false)
  f:Hide()
  self:UpdateStatus()
end

function UI:Show() self:Build(); self.frame:Show(); self.tabs:Show(ns.db.tab); self:UpdateStatus() end
function UI:Hide() if self.frame then self.frame:Hide() end end
function UI:Toggle() if self.frame and self.frame:IsShown() then self:Hide() else self:Show() end end
function UI:ShowTab(key) self:Show(); self.tabs:Show(key) end

-- "12 character(s) on 3 account(s)  |  1 trusted character(s) online"
function UI:StatusText()
  local chars, accounts = ns.Counts()
  local queue = ns.Comm.QueueLength()
  local online = ns.Comm.OnlineCount()
  local sync = queue > 0 and L.STATUS_SENDING:format(queue)
    or online > 0 and L.STATUS_ONLINE:format(online) or L.STATUS_QUIET
  local text = L.STATUS:format(ns.Plural(chars, L.CHARACTER, L.CHARACTERS), ns.Plural(accounts, L.ACCOUNT, L.ACCOUNTS), sync)
  -- ett konto som inte synkat på länge: det som visas för det kan vara gammalt
  local now = ns.Now()
  local parts = {}
  for _, a in ipairs(ns.Comm.Stale(now)) do
    parts[#parts + 1] = a.at and L.STATUS_STALE:format(a.label, W.Ago(a.at, now)) or L.STATUS_STALE_NEVER:format(a.label)
  end
  if #parts > 0 then text = text .. "  |  " .. W.Colored("warn", table.concat(parts, ", ")) end
  return text
end

function UI:UpdateStatus()
  if not self.frame then return end
  self.frame.status:SetText(self:StatusText())
  self.tabs:SetBadge("crafting", ns.UI_Home.ReadyCount(ns.db, ns.Now()))
end

function UI:FillTooltip(tt)
  tt:AddLine(L.TITLE, 1, 0.82, 0.25)
  tt:AddLine(self:StatusText(), 0.9, 0.9, 0.9)
  tt:AddLine(" ")
  tt:AddLine(L.MINIMAP_TIP_1, 0.8, 0.8, 0.8)
  tt:AddLine(L.MINIMAP_TIP_2, 0.8, 0.8, 0.8)
end

local function refreshAll()
  if UI.tabs and UI.frame and UI.frame:IsShown() then UI.tabs:Refresh() end
  UI:UpdateStatus()
end
function UI:Refresh() refreshAll() end
for _, ev in ipairs({ "DataChanged", "Tick", "SyncChanged", "SyncProgress" }) do
  ns:On(ev, function() ns.Debounce("RefreshUI", 0.1, refreshAll) end)
end
ns:On("Login", function() UI:Build() end)
