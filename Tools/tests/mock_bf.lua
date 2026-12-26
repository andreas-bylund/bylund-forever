-- Mock av de spel-API:er Bylund Forever använder utöver BylundUI:s mock_wow.lua: spelaren och addon-meddelanden.
-- Testerna ändrar M.* direkt. PLAYER_FIRST / PLAYER_SURNAME / PLAYER_CLASS (globala, sätts av run.py) väljer karaktär.
local M = {}

function M.install(mock)
  M.player = { name = rawget(_G, "PLAYER_FIRST") or "Bylund", surname = rawget(_G, "PLAYER_SURNAME") or "Priest",
    class = rawget(_G, "PLAYER_CLASS") or "PRIEST", faction = "Alliance", level = 42 }
  M.sent = {}           -- { prefix, text, channel, target } i den ordning de skickades
  M.throttle = 0        -- så många kommande SendAddonMessage nekas (resultat 3)
  M.combat = false

  _G.GetServerTime = function() return mock.now() end
  -- Forever: (förnamn, efternamn); realm finns inte
  _G.UnitName = function(u) if u == "player" then return M.player.name, M.player.surname end end
  _G.UnitNameUnmodified = _G.UnitName
  _G.Constants = { CharacterNameSeparatorConsts = { CHARACTERNAME_SURNAME_SEPARATOR = " " } }
  _G.UnitClass = function() return "Class", M.player.class end
  _G.UnitFactionGroup = function() return M.player.faction end
  _G.UnitLevel = function() return M.player.level end
  M.money = 0           -- GetMoney(); 0 som spelet svarar medan karaktären laddas
  _G.GetMoney = function() return M.money end
  -- XP och rested (Rested-modulen); Legacy-trädet finns inte i mocken (Well Rested = okänd) om inte M.wr sätts
  M.xp, M.xpMax, M.rested, M.resting, M.maxLevel, M.wr = 2000, 10000, 3000, true, 60, nil
  _G.UnitXP = function() return M.xp end
  _G.UnitXPMax = function() return M.xpMax end
  _G.GetXPExhaustion = function() return M.rested end
  _G.IsResting = function() return M.resting end
  _G.GetMaxPlayerLevel = function() return M.maxLevel end
  _G.C_Traits = {
    GetConfigIDByTreeID = function(tree) if M.wr ~= nil then return 777 end return nil end,
    GetNodeInfo = function(config, node) if config == 777 and node == 110301 then return { activeRank = M.wr, maxRanks = 5 } end end,
  }
  -- cooldowns (Cooldowns-modulen): kända spells och receptens cooldown i sekunder
  M.known, M.recipeCd = {}, {}
  _G.IsPlayerSpell = function(id) return M.known[id] == true end
  _G.C_SpellBook = { IsSpellKnown = function(id) return M.known[id] == true end }
  _G.C_TradeSkillUI = {
    GetRecipeInfo = function(id) if M.known[id] then return { recipeID = id, learned = true } end end,
    GetRecipeCooldown = function(id) local c = M.recipeCd[id]; if c and c > 0 then return c, c > 86400, 0, 0 end end,
  }
  _G.InCombatLockdown = function() return M.combat end
  _G.IsInGuild = function() return false end
  _G.RAID_CLASS_COLORS = { PRIEST = { colorStr = "ffffffff" }, MAGE = { colorStr = "ff3fc7eb" }, PALADIN = { colorStr = "fff48cba" } }
  _G.ERR_CHAT_PLAYER_NOT_FOUND_S = "No player named '%s' is currently playing."
  _G.C_ChatInfo = {
    RegisterAddonMessagePrefix = function() return true end,
    SendAddonMessage = function(prefix, text, channel, target)
      if M.throttle > 0 then M.throttle = M.throttle - 1; return 3 end
      assert(#text <= 255, "addon message over 255 bytes: " .. #text)
      M.sent[#M.sent + 1] = { prefix = prefix, text = text, channel = channel, target = target }
      return 0
    end,
  }
  M.filters = {}
  _G.ChatFrame_AddMessageEventFilter = function(event, fn) M.filters[#M.filters + 1] = { event = event, fn = fn } end
end

-- Tar ut allt som skickats sedan sist.
function M.take()
  local out = M.sent
  M.sent = {}
  return out
end

return M
