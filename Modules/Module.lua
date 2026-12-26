local ADDON, ns = ...
-- Module: namnrymden en inflyttad addon körs i. Cooldowns (från CraftCooldowns) och Rested (från RestedAlts) är
-- nästan orörda kopior av de gamla addonernas filer; de skrevs mot ett eget `ns` med ns.db.chars, ns.db.settings
-- osv. ns.NewModule ger dem ett `ns` som ser likadant ut men pekar in i Bylund Forever:
--   m.<allt annat>      faller igenom till roten (W, Print, Now, Call, On, Fire, UI, AccountLabel ...)
--   m.Debounce          egna nycklar (annars krockar t.ex. båda modulernas "Scan")
--   m.db.chars          rotens db.snap[dataset]: posterna ligger kvar i den gamla formen (name, class, account,
--                       updatedAt ...), plus t = updatedAt som Snap använder
--   m.db.settings, ui, popupSeen, probe, lastScan    rotens db[slot][...]
--   m.db.<allt annat>   rotens db (account, accounts, hidden, trusted)
--   m.Comm.OnLocalChange(urgent)   skickar den inloggade karaktärens post (Comm.Push)
--   m.UpdateExport      gör inget (filsynken följde inte med)
-- Datasetets rad på tråden är modulens gamla radformat (Store.Serialize/Deserialize), så det är redan testat.
local Store, Snap = ns.Store, ns.Snap

local OWN = { settings = true, ui = true, popupSeen = true, probe = true, lastScan = true }

-- opts: slot (nyckel i db), dataset, oldAddon (den gamla addonens namn), pushEvery (s mellan icke brådskande
-- sändningar av den egna posten; nil = direkt)
function ns.NewModule(tag, opts)
  local m = setmetatable({ tag = tag, opts = opts }, { __index = ns })
  m.Debounce = function(key, delay, fn) return ns.Debounce(tag .. ":" .. key, delay, fn) end
  m.UpdateExport = function() end

  local proxy = setmetatable({}, {
    __index = function(_, k)
      local db = ns.db
      if not db then return nil end
      if k == "chars" then
        db.snap[opts.dataset] = db.snap[opts.dataset] or {}
        return db.snap[opts.dataset]
      end
      if OWN[k] then return db[opts.slot][k] end
      return db[k]
    end,
    __newindex = function(_, k, v)
      local db = ns.db
      if OWN[k] then db[opts.slot][k] = v else db[k] = v end
    end,
  })
  ns:On("Loaded", function()
    rawset(m, "db", proxy)
    -- autoSync och debug är gemensamma: modulens settings faller igenom till rotens
    setmetatable(ns.db[opts.slot].settings, { __index = ns.db.settings })
  end)

  -- Den gamla addonen är fortfarande påslagen: då sköter den notiser och pop-up, så det inte blir dubbelt.
  function m.OldLoaded()
    if not (C_AddOns and C_AddOns.IsAddOnLoaded) then return false end
    local ok, v = pcall(C_AddOns.IsAddOnLoaded, opts.oldAddon)
    return ok and v == true
  end

  local function pushNow()
    if not ns.db then return end
    local key = ns.PlayerKey()
    local rec = Snap.Get(ns.db, opts.dataset, key)
    if rec and ns.Comm then ns.Comm.Push(Snap.Line(opts.dataset, key, rec)) end
  end
  m.Comm = setmetatable({
    OnLocalChange = function(urgent)
      if urgent or not opts.pushEvery then pushNow() else m.Debounce("Push", opts.pushEvery, pushNow) end
    end,
  }, { __index = function(_, k) return ns.Comm and ns.Comm[k] end })
  return m
end

-- Registrerar modulens dataset. Kallas från modulens egen Module.lua när dess Store är laddad.
function ns.RegisterModuleDataset(m, extra)
  local S = m.Store
  local def = {
    name = m.opts.dataset, kind = "snap",
    encode = function(rec) return S.Serialize(rec) end,
    decode = function(payload)
      local rec = S.Deserialize(payload)
      if rec and rec.realm and rec.realm ~= "" then return nil end   -- Forever har inga realms
      return rec
    end,
    onMerge = function(db, key, rec)
      rec.updatedAt = rec.updatedAt or rec.t
      Store.CHAR.onMerge(db, key, rec)   -- kontots namn och "senast sedd"
      if extra and extra.onMerge then extra.onMerge(db, key, rec) end
    end,
  }
  return Store.Register(def)
end

ns.CD = ns.NewModule("CD", { slot = "cd", dataset = "cd", oldAddon = "CraftCooldowns" })
ns.RS = ns.NewModule("RS", { slot = "rested", dataset = "rested", oldAddon = "RestedAlts", pushEvery = 60 })
