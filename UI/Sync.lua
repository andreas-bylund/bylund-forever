local ADDON, ns = ...
-- Fliken "Sync": lägg till en karaktär på ett annat konto, "Sync now", förfrågningar som väntar (överst) och de
-- betrodda karaktärerna med status (online/offline/inte hörd). Klick ger en meny. Utan konton: hur man gör,
-- steg för steg. Med Debug messages på (Settings: Data) syns också ett hastighetstest och, längst ner, sessionens siffror
-- (skickat, mottaget, kvar i kön, hur ofta spelet bromsat).
local W, L = ns.W, ns.L
local UI_Sync = {}
ns.UI_Sync = UI_Sync

function UI_Sync.Entries(db)
  local out = {}
  local keys = {}
  for key in pairs(db.pending) do keys[#keys + 1] = key end
  table.sort(keys)
  for _, key in ipairs(keys) do out[#out + 1] = { key = key, kind = "pending", info = db.pending[key] } end
  for _, key in ipairs(ns.Comm.Targets()) do out[#out + 1] = { key = key, kind = "trusted", how = db.trusted[key] } end
  return out
end

function UI_Sync.StatsText()
  local s = ns.Comm.stats
  local text = L.SYNC_STATS:format(s.sent, s.received, ns.Comm.QueueLength(), s.snaps, s.logs)
  if s.throttled > 0 then text = text .. L.SYNC_STATS_THROTTLE:format(s.throttled) end
  return text
end

function UI_Sync.Build(page)
  local db = ns.db
  local intro = W.Label(page, L.SYNC_INTRO, "GameFontHighlightSmall", "muted")
  intro:SetPoint("TOPLEFT", 2, 0); intro:SetPoint("TOPRIGHT", -2, 0)
  intro:SetJustifyH("LEFT")

  local bar = CreateFrame("Frame", nil, page)
  bar:SetPoint("TOPLEFT", intro, "BOTTOMLEFT", -2, -8); bar:SetPoint("TOPRIGHT", intro, "BOTTOMRIGHT", 2, -8)
  bar:SetHeight(26)
  local name = W.TextBox(bar, 170, L.SYNC_ADD_HINT, nil, 48)
  name:SetPoint("LEFT", 6, 0)
  local function add()
    local ok, err = ns.Comm.Add(name:GetText())
    if ok then name:SetValue(""); name:ClearFocus() else ns.Print(err) end
  end
  local addB = W.GoldButton(bar, L.SYNC_ADD, 70, 22, add)
  addB:SetPoint("LEFT", name, "RIGHT", 8, 0)
  local autoSync = W.Checkbox(bar, L.SET_AUTOSYNC, db.settings.autoSync, function(v) ns.db.settings.autoSync = v; ns:Fire("SyncChanged") end,
    L.SET_AUTOSYNC_TIP)
  autoSync:SetPoint("LEFT", addB, "RIGHT", 12, 0)
  name:SetScript("OnEnterPressed", add)
  W.Tooltip(addB, L.SYNC_ADD, L.SYNC_ADD_TIP)
  local now = W.GoldButton(bar, L.SYNC_NOW, 90, 22, function() ns.Comm.HelloAll() end)
  now:SetPoint("RIGHT", 0, 0)
  local testB = W.GoldButton(bar, L.SYNC_TEST, 100, 22, function()
    local target
    for _, key in ipairs(ns.Comm.Targets()) do
      if ns.Comm.PeerStatus(key) == "online" then target = key; break end
    end
    if not target then ns.Print(L.SYNC_TEST_NONE) return end
    local started = ns.Comm.SpeedTest(target, function(r)
      ns.db.speedTest = { at = ns.Now(), n = r.n, seconds = r.seconds, throttled = r.throttled, arrived = r.arrived }
      ns.Print(L.SYNC_TEST_DONE:format(r.n, r.seconds, r.n / r.seconds, r.throttled,
        r.arrived and L.SYNC_TEST_ARRIVED:format(r.arrived, r.n) or L.SYNC_TEST_NO_ANSWER))
      ns:Fire("SyncChanged")
    end)
    if started then ns.Print(L.SYNC_TEST_START:format(ns.Comm.TEST_COUNT, target)) end
  end)
  testB:SetPoint("RIGHT", now, "LEFT", -8, 0)
  W.Tooltip(testB, L.SYNC_TEST, L.SYNC_TEST_TIP)

  local stats = W.Label(page, "", "GameFontHighlightSmall", "dim")
  stats:SetPoint("BOTTOMLEFT", 2, 2); stats:SetPoint("BOTTOMRIGHT", -2, 2)
  stats:SetJustifyH("LEFT")
  stats:SetWordWrap(false)

  local function menu(e, row)
    local items = { { text = e.key, header = true } }
    if e.kind == "pending" then
      items[#items + 1] = { text = L.MENU_TRUST, onClick = function() ns.Comm.Trust(e.key, "manual"); ns.Comm.Hello(e.key) end }
      items[#items + 1] = { text = L.MENU_IGNORE, onClick = function() ns.Comm.Ignore(e.key) end }
    else
      items[#items + 1] = { text = L.MENU_SYNC, onClick = function() ns.Comm.Hello(e.key) end }
      items[#items + 1] = { text = L.MENU_UNTRUST, role = "bad", onClick = function() ns.Comm.Untrust(e.key) end }
    end
    W.ShowPopup(row, items, 220)
  end
  local list = W.VirtualList(page, 44, { onClick = function(e, row) menu(e, row) end })
  list:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -8)
  list:SetPoint("BOTTOMRIGHT", stats, "TOPRIGHT", 2, 22)
  -- inga konton än: hur man gör, steg för steg
  local empty = W.Panel(page, "right")
  empty:SetPoint("TOPLEFT", list, "TOPLEFT", 0, -4); empty:SetPoint("TOPRIGHT", list, "TOPRIGHT", 0, -4)
  empty:SetHeight(186)
  local head = W.Label(empty, L.SYNC_STEPS, "GameFontNormal", "title")
  head:SetPoint("TOPLEFT", 16, -14)
  for i, text in ipairs({ L.SYNC_STEP_1, L.SYNC_STEP_2, L.SYNC_STEP_3 }) do
    local y = -44 - (i - 1) * 28
    local n = W.Label(empty, tostring(i), "GameFontNormalLarge", "title")
    n:SetPoint("TOPLEFT", 16, y)
    local t = W.Label(empty, text, "GameFontHighlight", "text")
    t:SetPoint("TOPLEFT", 40, y - 2); t:SetPoint("RIGHT", -16, 0)
    t:SetJustifyH("LEFT")
  end
  local after = W.Label(empty, L.SYNC_STEPS_END, "GameFontHighlightSmall", "muted")
  after:SetPoint("TOPLEFT", 16, -136); after:SetPoint("RIGHT", -16, 0)
  after:SetJustifyH("LEFT")

  local function fill(row, e)
    row.icon:SetTexture(e.kind == "pending" and "Interface\\Icons\\INV_Letter_15" or "Interface\\Icons\\Spell_Holy_Silence")
    if e.kind == "pending" then
      local acc = (e.info.label and e.info.label ~= "") and e.info.label or tostring(e.info.account):sub(1, 4)
      row.title:SetText(L.SYNC_PENDING:format(e.key))
      row.sub:SetText(L.SYNC_PENDING_SUB:format(acc, W.Ago(e.info.at, ns.Now())))
      row:SetBadge(L.BADGE_PENDING, "warn")
      return
    end
    local ch = ns.Snap.Get(db, "char", e.key)
    row.title:SetText(ch and (ns.UI_Characters.ClassColor(ch.class) .. e.key .. "|r") or e.key)
    local status, heardAt = ns.Comm.PeerStatus(e.key)
    local st = status == "online" and L.SYNC_ONLINE:format(W.Ago(heardAt, ns.Now()))
      or status == "offline" and L.SYNC_OFFLINE or L.SYNC_NEVER
    local acc = ch and ns.AccountLabel(ch.account) or "?"
    local at = ch and db.accounts[ch.account] and db.accounts[ch.account].syncedAt
    if at then acc = acc .. "  |  " .. L.SYNC_SYNCED:format(W.Ago(at, ns.Now())) end
    if e.how == "auto" then acc = acc .. "  |  " .. L.SYNC_AUTO end
    row.sub:SetText(L.SYNC_TRUSTED_SUB:format(acc, st))
    if status == "online" then row:SetBadge(L.BADGE_ONLINE, "good") else row:SetBadge(L.BADGE_TRUSTED, "dim") end
  end

  local api = {}
  function api.Refresh()
    db = ns.db
    local entries = UI_Sync.Entries(db)
    empty:SetShown(#entries == 0)
    list:Render(entries, fill)
    stats:SetText(UI_Sync.StatsText())
    -- siffrorna och hastighetstestet är för felsökning
    stats:SetShown(db.settings.debug); testB:SetShown(db.settings.debug)
    now:SetShown(#entries > 0)
    autoSync:SetValue(db.settings.autoSync)
  end
  api.OnShow = api.Refresh
  api.list, api.stats, api.name, api.addButton, api.syncButton = list, stats, name, addB, now
  api.testButton, api.autoSync, api.steps = testB, autoSync, empty
  api.Refresh()
  return api
end
