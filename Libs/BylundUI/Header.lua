local ADDON, ns = ...
local W = ns.W or {}; ns.W = W

-- Header like the journal's dungeon header: icon, large gold title, muted sub line. h:Set(icon, title, sub).
-- Anchor the width yourself (TOPLEFT/TOPRIGHT); the height is set here.
function W.Header(parent, height)
  local h = W.Panel(parent, "header", 10, 2, 0.16)
  h:SetHeight(height or 62)
  h.icon = h:CreateTexture(nil, "ARTWORK")
  h.icon:SetSize(44, 44)
  h.icon:SetPoint("LEFT", 12, 0)
  h.icon:SetTexCoord(0.06, 0.94, 0.06, 0.94)
  h.title = W.Label(h, "", "GameFontNormalHuge", "title")
  h.title:SetPoint("TOPLEFT", h.icon, "TOPRIGHT", 12, -2)
  h.title:SetPoint("RIGHT", -12, 0)
  h.title:SetWordWrap(false)
  W.Shadow(h.title)
  h.sub = W.Label(h, "", "GameFontHighlightSmall", "dim")
  h.sub:SetPoint("BOTTOMLEFT", h.icon, "BOTTOMRIGHT", 13, 3)
  h.sub:SetPoint("RIGHT", -12, 0)
  h.sub:SetWordWrap(false)
  function h:Set(icon, title, sub)
    if icon then self.icon:SetTexture(icon); self.icon:Show() else self.icon:Hide() end
    self.title:SetText(title or "")
    self.sub:SetText(sub or "")
  end
  return h
end
