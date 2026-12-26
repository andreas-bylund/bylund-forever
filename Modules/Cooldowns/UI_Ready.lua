local ADDON, root = ...
local ns = root.CD   -- modulens namnrymd (Modules\Module.lua); koden nedan kommer från CraftCooldowns
-- En rad i pop-upen (rotens UI\Away.lua) för en klar cooldown: ikon, karaktär i klassfärg, cooldown, konto, hur länge
-- den har stått klar och vad den ger. Den här karaktärens rader är markerade med "Now".
local W, L, Store = ns.W, ns.L, ns.Store
local UI_Ready = {}
ns.UI_Ready = UI_Ready

local function icon(e)
  local tex
  if e.def.item and C_Item and C_Item.GetItemIconByID then
    local ok, t = pcall(C_Item.GetItemIconByID, e.def.item); if ok then tex = t end
  end
  local spell = e.cd.spellID or (e.def.spells[1] and e.def.spells[1][1])
  if not tex and spell and C_Spell and C_Spell.GetSpellTexture then
    local ok, t = pcall(C_Spell.GetSpellTexture, spell); if ok then tex = t end
  end
  return tex or "Interface\\Icons\\INV_Misc_QuestionMark", spell
end

-- new = inte visad förut.
function UI_Ready.Fill(row, e, new)
  local tex, spell = icon(e)
  row.icon:SetTexture(tex)
  if e.def.item then row.tipItem = e.def.item else row.tipSpell = spell end
  row.title:SetText(ns.UI_List.ClassColor(e.char.class) .. e.char.name .. "|r  " .. e.def.name)
  local since = e.expiresAt > 0 and L.POPUP_SINCE:format(W.Ago(e.expiresAt, ns.Now())) or L.READY
  local sub = ("%s  |  %s"):format(ns.AccountLabel(e.char.account), since)
  local p = ns.Prices.ForEntry(e, e.key == ns.Scanner.PlayerKey())
  if p and p.best then
    sub = sub .. "  |  " .. ns.Prices.Text(p.best.profit) .. " (" .. ns.Prices.Text(p.best.perDay, L.PER_DAY) .. ")"
      .. (#e.def.spells > 1 and (" " .. p.best.name) or "")
  end
  row.sub:SetText(sub)
  local me = ns.Scanner.PlayerKey()
  if e.key == me then row:SetBadge(L.POPUP_NOW, "good")
  elseif new then row:SetBadge(L.POPUP_NEW, "warn")
  else row:SetBadge("", "dim") end
  row:SetSelected(e.key == me)
end
