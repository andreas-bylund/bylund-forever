local ADDON, root = ...
local ns = root.RS   -- modulens namnrymd (Modules\Module.lua); koden nedan kommer från RestedAlts
-- Sidan "Characters: Rested XP": en rad per karaktär i samma stil som Everyone (UI\Characters.lua), med en stapel för hur
-- nära taket den är. Kolumnerna går att sortera (sparas i db.ui.sort); "By account" håller ihop varje kontos karaktärer
-- och sorterar inom kontot. Klick ger karaktärens meny, tooltipen visar hur värdet är framräknat (även Well Rested).
local W, L, Store = ns.W, ns.L, ns.Store
local UI_List = {}
ns.UI_List = UI_List

function UI_List.ClassColor(class)
  local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
  if c and c.colorStr then return "|c" .. c.colorStr end
  return "|cffffffff"
end

-- "PALADIN" -> Interface\Icons\ClassIcon_Paladin
function UI_List.ClassIcon(class)
  if type(class) ~= "string" or class == "" then return "Interface\\Icons\\INV_Misc_QuestionMark" end
  return "Interface\\Icons\\ClassIcon_" .. class:sub(1, 1):upper() .. class:sub(2):lower()
end

-- Lokal klocktid för en servertid, t.ex. "Tue 22:51", eller "25 Jan" när den ligger mer än sex dagar bort: då säger
-- veckodagen inte vilken vecka (servertid och lokal tid är samma epoch).
function UI_List.Clock(serverTime)
  if not date or not serverTime or serverTime <= 0 then return "" end
  if math.abs(serverTime - ns.Now()) > 6 * 86400 then return date("%d %b", serverTime) end
  return date("%a %H:%M", serverTime)
end

local function big(n)
  n = math.floor((tonumber(n) or 0) + 0.5)
  if BreakUpLargeNumbers then
    local ok, s = pcall(BreakUpLargeNumbers, n)
    if ok and s then return s end
  end
  return tostring(n)
end

local COLUMNS = {
  { key = "char", label = L.COL_CHARACTER, w = 0 },
  { key = "level", label = L.COL_LEVEL, w = 54, align = "RIGHT", defaultDesc = true, tip = L.COL_LEVEL_TIP },
  { key = "rested", label = "    " .. L.COL_RESTED, w = 210, defaultDesc = true, tip = L.COL_RESTED_TIP },
  { key = "where", label = L.COL_WHERE, w = 90, align = "RIGHT", tip = L.COL_WHERE_TIP },
  { key = "left", label = L.COL_LEFT, w = 90, align = "RIGHT" },
  { key = "at", label = L.COL_AT, w = 100, align = "RIGHT" },
}

function UI_List.Build(page)
  local db = ns.db
  local top = CreateFrame("Frame", nil, page)
  top:SetPoint("TOPLEFT"); top:SetPoint("TOPRIGHT"); top:SetHeight(24)

  local hideMaxed = W.Checkbox(top, L.HIDE_MAXED, db.settings.hideMaxed, function(v)
    db.settings.hideMaxed = v; ns:Fire("DataChanged")
  end, L.HIDE_MAXED_TIP)
  hideMaxed:SetPoint("RIGHT", -108, 0)
  local group = W.Checkbox(top, L.GROUP_ACCOUNT, db.ui.groupByAccount, function(v)
    db.ui.groupByAccount = v; ns:Fire("DataChanged")
  end, L.GROUP_ACCOUNT_TIP)
  group:SetPoint("RIGHT", hideMaxed, "LEFT", -98, 0)
  local summary = W.Label(top, "", "GameFontHighlight", "text")
  summary:SetPoint("LEFT", 4, 0); summary:SetPoint("RIGHT", group, "LEFT", -10, 0)
  summary:SetWordWrap(false)

  local C = ns.UI_Characters
  local playerKey, tbl
  tbl = W.Table(page, COLUMNS, {
    sort = db.ui.sort, defaultSort = { key = "left", desc = false }, noTitle = true, rowH = C.ROW_H, headH = 22,
    font = "GameFontHighlight", rowTip = root.L.CH_TIP,
    onClick = C.OnClick,
    onRow = C.CreateRow,
    fillRow = function(r, e, x, w)
      local est = e.est
      C.FillRow(r, x, w, e.key, e.char)
      if not est then C.FillMeter(r, tbl, "rested", nil, W.Colored("dim", L.MAX_LEVEL))
      else
        C.FillMeter(r, tbl, "rested", est.capShare > 0 and est.share / est.capShare or 0,
          est.full and W.Colored("good", Store.Percent(est.share)) or Store.Percent(est.share),
          L.OF_CAP:format(Store.Percent(est.capShare)), est.full and "good" or "title")
      end
    end,
    tooltipFn = function(e, tt)
      local ch, est, now = e.char, e.est, ns.Now()
      tt:AddLine(ch.name, 1, 0.82, 0.25)
      tt:AddLine(ns.AccountLabel(ch.account) .. (e.key == playerKey and (", " .. L.THIS_CHAR) or ""), 0.8, 0.8, 0.8)
      local into = (tonumber(ch.xpMax) or 0) > 0 and (ch.xp or 0) / ch.xpMax or 0
      tt:AddLine(L.TIP_LEVEL:format(ch.level or 0, Store.Percent(into)), 0.8, 0.8, 0.8)
      if not est then
        tt:AddLine(L.TIP_MAXED, 0.8, 0.8, 0.8, true)
      else
        tt:AddLine(L.TIP_RESTED:format(big(est.rested), big(est.cap), Store.Percent(est.share)), 1, 1, 1)
        if est.full then
          if est.fullAt > 0 and est.fullAt <= now then tt:AddLine(L.TIP_FULL_SINCE:format(W.Ago(est.fullAt, now)), 0.3, 1, 0.3) end
        else
          local rate = ("%.1f%%"):format(est.perDay * 100)
          if ch.resting then tt:AddLine(L.TIP_RATE:format(rate), 0.8, 0.8, 0.8, true)
          else tt:AddLine(L.TIP_RATE_OUTSIDE:format(rate), 1, 0.6, 0.2, true) end
          tt:AddLine(L.TIP_FULL_AT:format(UI_List.Clock(est.fullAt), Store.FormatRemaining(e.remaining) or "?"), 0.8, 0.8, 0.8)
        end
        tt:AddLine((est.capSeen and L.TIP_CAP_SEEN or L.TIP_CAP_ASSUMED):format(Store.Percent(est.capShare)), 0.8, 0.8, 0.8, true)
        if ch.wr then tt:AddLine(L.TIP_WR:format(ch.wr, Store.WR_MAX), 0.8, 0.8, 0.8)
        else tt:AddLine(L.TIP_WR_UNKNOWN, 1, 0.82, 0.25, true) end
      end
      tt:AddLine(L.TIP_UPDATED:format(W.Ago(ch.updatedAt, now), UI_List.Clock(ch.updatedAt)), 0.8, 0.8, 0.8)
    end,
  })
  tbl:SetPoint("TOPLEFT", top, "BOTTOMLEFT", 0, -4)
  tbl:SetPoint("BOTTOMRIGHT", 0, 0)
  UI_List.table = tbl

  local function cell(e, key)
    local ch, est = e.char, e.est
    if key == "level" then return tostring(ch.level or "")
    elseif key == "where" then
      if not est then return "" end
      return ch.resting and L.WHERE_INN or W.Colored("warn", L.WHERE_OUTSIDE)
    elseif key == "left" then
      if not est then return "" end
      if est.full then return W.Colored("good", L.FULL) end
      return Store.FormatRemaining(e.remaining) or ""
    elseif key == "at" then
      return (est and not est.full) and UI_List.Clock(est.fullAt) or ""
    end
    return ""
  end
  local function value(e, key)
    local ch, est = e.char, e.est
    local v
    if key == "char" then v = ch.name:lower()
    elseif key == "level" then v = (ch.level or 0) + ((est and (ch.xp or 0) / ch.xpMax) or 0) * 0.99
    elseif key == "rested" then v = est and est.share or -1
    elseif key == "where" then v = not est and 2 or (ch.resting and 0 or 1)
    else v = est and e.remaining or 1e12 end   -- left, at
    if db.ui.groupByAccount then
      if type(v) == "number" then v = ("%020.4f"):format(v + 10) end
      return ns.AccountLabel(ch.account):lower() .. "\001" .. v
    end
    return v
  end

  local api = {}
  function api.Refresh()
    playerKey = ns.Scanner.PlayerKey()
    local entries = Store.Entries(db, ns.Now(), { hidden = db.hidden, hideMaxed = db.settings.hideMaxed })
    tbl:Render(entries, nil, cell, value, L.NO_DATA)
    -- "2 characters are fully rested  |  next: Bylund Rogue in 3d 5h"
    local full, nxt = 0, nil
    for _, e in ipairs(entries) do
      if e.full then full = full + 1
      elseif e.est and e.remaining < math.huge and (not nxt or e.remaining < nxt.remaining) then nxt = e end
    end
    local text = full == 0 and L.SUM_NONE or full == 1 and L.SUM_ONE or L.SUM_N:format(full)
    if nxt then text = text .. "   |   " .. L.SUM_NEXT:format(nxt.key, Store.FormatRemaining(nxt.remaining) or "?") end
    summary:SetText(#entries > 0 and text or "")
    group:SetShown(select(2, ns.Counts()) > 1)
    hideMaxed:SetValue(db.settings.hideMaxed); group:SetValue(db.ui.groupByAccount)
  end
  api.OnShow = api.Refresh
  api.table, api.summary = tbl, summary
  api.cell, api.value = cell, value
  api.Refresh()
  return api
end
