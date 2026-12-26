local ADDON, ns = ...
-- Forget: ta bort en karaktär från alla konton. "Forget this character" i Characters skriver en post i datasetet
-- "forgot" (nyckel = karaktären, t = när) och rensar allt om karaktären som inte är nyare än så. Posten synkas
-- som allt annat, och varje konto som får den rensar på samma sätt (onMerge). Store.Forgotten gör att gamla
-- poster inte tas emot igen. Loggar karaktären in igen skapas nya poster med senare tid, och den finns då igen.
local Store, Snap = ns.Store, ns.Snap
local Forget = {}
ns.Forget = Forget

-- Tar bort allt om key som inte är nyare än t. Returnerar antal borttagna poster.
function Forget.Purge(db, key, t)
  local n = 0
  for ds, def in pairs(Store.datasets) do
    if ds ~= "forgot" then
      if def.kind == "snap" then
        local rec = db.snap and db.snap[ds] and db.snap[ds][key]
        if rec and (tonumber(rec.t) or 0) <= t then db.snap[ds][key] = nil; n = n + 1 end
      else
        local l = db.log and db.log[ds] and db.log[ds][key]
        if l and l.list then
          local kept = {}
          local last = l.list[#l.list]
          for _, e in ipairs(l.list) do
            if e.t > t then kept[#kept + 1] = e else n = n + 1 end
          end
          if last then l.base = math.max(tonumber(l.base) or 0, last.s) end   -- löpnumren börjar inte om
          l.list = kept
        end
      end
    end
  end
  if db.hidden then db.hidden[key] = nil end
  if db.trusted and db.trusted[key] == "auto" then db.trusted[key] = nil end
  return n
end

Store.Register({
  name = "forgot", kind = "snap", fields = {},
  onMerge = function(db, key, rec) Forget.Purge(db, key, tonumber(rec.t) or 0) end,
})

-- Glöm karaktären här och på de andra kontona. Den inloggade karaktären går inte att glömma.
function Forget.Character(key)
  local db = ns.db
  if not db or key == ns.PlayerKey() then return false end
  local rec = Snap.Put(db, "forgot", key, {}, ns.Now())
  if ns.Comm then ns.Comm.Push(Snap.Line("forgot", key, rec)) end
  ns:Fire("DataChanged")
  ns:Fire("SyncChanged")
  return true
end
