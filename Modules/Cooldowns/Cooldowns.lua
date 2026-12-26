local ADDON, root = ...
local ns = root.CD   -- modulens namnrymd (Modules\Module.lua); koden nedan kommer från CraftCooldowns
-- GENERERAD av Tools/gen_cooldowns.py från wago.tools DB2, bygge 1.60.1.71139. Ändra inte för hand.
-- key: stabil nyckel i SavedVariables. spells: { spellID, namn, sekunder } (längsta först); alla spells i en grupp
-- delar samma timer (samma SpellCategory). short = längsta cooldown under 20 h.
-- Efter sekunderna (om spellen skapar ett föremål): produktens itemID, antal, { reagens-itemID, antal, ... }.
-- essences (Dedicated Study): föremålen den slumpar mellan; essenceCount = väntat antal (min-max).
ns.COOLDOWN_BUILD = "1.60.1.71139"
ns.COOLDOWNS = {
  { key = "alch-transmute", name = "Transmute", profession = 171, professionName = "Alchemy", category = 310, short = false, spells = {
    { 17187, "Transmute: Arcanite", 169200, 12360, 1, { 12359, 1, 12363, 1 } },
    { 1317279, "Transmute: Legionite", 169200, 251290, 1, { 251291, 1, 248819, 1 } },
    { 17559, "Transmute: Air to Fire", 82800, 7078, 1, { 7082, 1 } },
    { 17560, "Transmute: Fire to Earth", 82800, 7076, 1, { 7078, 1 } },
    { 17561, "Transmute: Earth to Water", 82800, 7080, 1, { 7076, 1 } },
    { 17562, "Transmute: Water to Air", 82800, 7082, 1, { 7080, 1 } },
    { 17563, "Transmute: Undeath to Water", 82800, 7080, 1, { 12808, 1 } },
    { 17564, "Transmute: Water to Undeath", 82800, 12808, 1, { 7080, 1 } },
    { 17565, "Transmute: Life to Earth", 82800, 7076, 1, { 12803, 1 } },
    { 17566, "Transmute: Earth to Life", 82800, 12803, 1, { 7076, 1 } },
    { 22430, "Refined Scale of Onyxia", 7200, 17967, 1, { 15410, 1 } },
  } },
  { key = "alch-iron-to-gold", name = "Iron to Gold", profession = 171, professionName = "Alchemy", category = 0, short = true, spells = {
    { 11479, "Transmute: Iron to Gold", 3600, 3577, 1, { 3575, 1 } },
  } },
  { key = "alch-mithril-to-truesilver", name = "Mithril to Truesilver", profession = 171, professionName = "Alchemy", category = 0, short = true, spells = {
    { 11480, "Transmute: Mithril to Truesilver", 3600, 6037, 1, { 3860, 1 } },
  } },
  { key = "tail-mooncloth", name = "Mooncloth", profession = 197, professionName = "Tailoring", category = 0, short = false, spells = {
    { 18560, "Mooncloth", 342000, 14342, 1, { 14256, 2 } },
  } },
  { key = "item-salt-shaker", name = "Salt Shaker", profession = 165, professionName = "Leatherworking", item = 15846, short = false, spells = {
    { 19566, "Salt Shaker", 255600, 15409, 1, { 8150, 1 } },
  } },
  { key = "legacy-dedicated-study", name = "Dedicated Study", profession = 0, professionName = "Legacy", category = 2615, legacy = true, short = false, essences = { 7076, 7078, 7080, 7082 }, essenceCount = 3, essenceMin = 2, essenceMax = 4, spells = {
    { 1225469, "Dedicated Study", 82800 },
  } },
}
