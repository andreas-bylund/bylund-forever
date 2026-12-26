-- Naowh Forever-utseendet i en egen körning: addonen laddas med en mockad NaowhForever och utan
-- EllesmereUI, så Naowh-leverantören väljs vid laddning och tar över vid PLAYER_LOGIN.
local ADDON_DIR, ADDON_NAME = ADDON_DIR, ADDON_NAME
local mock = dofile(MOCK_PATH)
mock.install()
local bf = dofile(MOCK_BF_PATH)
bf.install(mock)

local passed, failed = 0, 0
local function check(cond, msg)
  if cond then passed = passed + 1 else failed = failed + 1; io.write("FAIL: ", msg, "\n") end
end
local function run(seconds) for _ = 1, math.ceil(seconds / 0.5) do mock.advance(0.5) end end

local function loadAddon(dir, toc, nsTable, addonName)
  for raw in io.lines(dir .. "/" .. toc) do
    local line = raw:gsub("\r", "")
    if line ~= "" and not line:match("^#") then
      local chunk, err = loadfile(dir .. "/" .. line:gsub("\\", "/"))
      assert(chunk, err)
      chunk(addonName, nsTable)
    end
  end
end

_G.EllesmereUI = nil
_G.CreateFont = function(name)
  local f = { name = name }
  function f:SetFont(p, s, fl) self.font = { p, s, fl } end
  function f:SetTextColor(r, g, b) self.color = { r, g, b } end
  return f
end
local ICON = "Interface\\Icons\\INV_Misc_Coin_02"
_G.C_AddOns.GetAddOnMetadata = function(_, field) if field == "IconTexture" then return ICON end return "0.1.0" end

-- mockad NaowhForever: bara det BylundUI:s Naowh-leverantör använder; anropen sparas
local calls = { border = {}, titleBar = {}, backdrop = {}, card = 0, paint = 0 }
local NF = { CODE_BUILD = "1.6.2" }
NF.THEME = {
  bg = { r = 0.10, g = 0.106, b = 0.114 }, panel = { r = 0.118, g = 0.125, b = 0.133 }, line = { r = 0.216, g = 0.231, b = 0.251 },
  fg = { r = 0.94, g = 0.945, b = 0.953 }, muted = { r = 0.604, g = 0.62, b = 0.651 }, accent = { r = 0, g = 0.569, b = 0.929 },
}
NF.Skin = function() return "" end
NF.UIFontPath = function() return "Naowh.ttf" end
NF.HeadingFontPath = function() return "NaowhHeading.ttf" end
NF.Font = function(parent, size, flags, color, heading)
  local fs = parent:CreateFontString()
  fs.nf = { size = size, heading = heading, color = color }
  return fs
end
NF.Solid = function(parent, layer, c, a)
  local t = parent:CreateTexture(nil, layer)
  t.solid = { c = c, a = a }
  return t
end
NF.Border = function(frame, c)
  local b = { frame = frame, color = c }
  function b:SetColor(r, g, bb, a) self.now = { r, g, bb, a } end
  calls.border[frame] = b
  return b
end
NF.Hairline = function(t) t:SetHeight(1) end
local Parts = {}
Parts.Backdrop = function(frame)
  calls.backdrop[frame] = true
  local bd = {}
  function bd:Card(...) calls.card = calls.card + 1; self.card = { ... } end
  function bd:Paint(a) calls.paint = calls.paint + 1; self.alpha = a end
  return bd
end
Parts.TitleBar = function(window, title)
  calls.titleBar[window] = title
  window.logo = CreateFrame("Button", nil, window)
  window.logo.icon = window.logo:CreateTexture()
  window.title = NF.Font(window, 20, nil, NF.THEME.fg, true)
  window.title:SetText(title)
  return CreateFrame("Button", nil, window)
end
NF.Shared = { Parts = Parts, Style = { WINDOW_HEADER = 52, BORDER_RGB = { r = 0, g = 0, b = 0 }, TAB_H = 26, TAB_SIZE = 12,
  TAB_SELECTED_FILL = 0.22 } }
_G.NaowhForever = NF

local ns = {}
loadAddon(ADDON_DIR, ADDON_NAME .. ".toc", ns, ADDON_NAME)
local W = ns.W

io.write("\n== Naowh Forever look\n")
check(ns.skinSuite == "naowh" and not ns.euiRegistered and W.SkinName() == nil, "Naowh Forever found at load; the look waits for login")
mock.fire("PLAYER_LOGIN")
run(3.5)
check(W.SkinName() == "naowh" and W.ThemeKey() == "naowh" and W.Theme().flat == true and W.EUI() == nil, "login: the flat naowh theme is active")
local f = ns.UI.frame
check(f and calls.backdrop[f] and calls.titleBar[f] == "Bylund Forever" and calls.border[f], "main window: Naowh backdrop, edge and title bar")
check(f.title.nf and f.title.nf.size == 20 and select(5, f.content:GetPoint()) == -58 and select(4, f.content:GetPoint()) == 6,
  "content sits in the card under the 52 px title bar")
local tabs = ns.UI.tabs
local nav = tabs.nav
check(#tabs.buttons == 0 and nav.gold.onRestyle and nav.gold.text._textColor[1] == NF.THEME.muted.r, "the side menu has Naowh's muted labels")
ns.UI:Show()
for _, key in ipairs(tabs.order) do
  local ok, err = pcall(function() tabs:Show(key) end)
  check(ok, "page " .. key .. " opens in the Naowh look (" .. tostring(err) .. ")")
end
tabs:Show("sync")
check(nav.settings.bg._color[3] == NF.THEME.accent.b and nav.settings.bg._color[4] == 0.22 and nav.settings.text._textColor[1] == NF.THEME.fg.r
  and nav.home.bg._color[4] == 0 and tabs.subs.sync.on and tabs.subs.sync.text._textColor[1] == NF.THEME.fg.r, "the picked section has the accent wash")
local st = (tabs:Show("settings") or tabs:Page("settings"))
check(st.buttons.resetWin.nwBorder and st.account.nwBorder and st.checks.minimap.nwBorder, "settings: buttons, edit box and checkboxes are skinned")
check(f.content.parchment and not f.content.parchment:IsShown(), "no parchment in a window made after the look took over")
check(W.SkinErrors == nil, "no painter errors (" .. tostring(W.SkinLastError) .. ")")

io.write(("\nnaowh: %d passed, %d failed\n"):format(passed, failed))
return failed == 0
