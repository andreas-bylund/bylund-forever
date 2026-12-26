-- Laddar mockarna och addonen i toc-ordning. Lämnar globalerna mock, bf (mock_bf), ns samt check/section/run och
-- räknarna PASSED/FAILED kvar, så run.py och testfilerna kan fortsätta i samma Lua-miljö.
-- NO_LOGIN = true: ADDON_LOADED och PLAYER_LOGIN skickas inte (testet gör det själv).
mock = dofile(MOCK_PATH)
mock.install()
bf = dofile(MOCK_BF_PATH)
bf.install(mock)

PASSED, FAILED = 0, 0
function check(cond, msg)
  if cond then PASSED = PASSED + 1 else FAILED = FAILED + 1; io.write("FAIL: ", tostring(msg), "\n") end
end
function section(name) io.write("\n== ", name, "\n") end
function run(seconds) for _ = 1, math.ceil(seconds / 0.25) do mock.advance(0.25) end end

function loadAddon(dir, toc, nsTable, addonName)
  for raw in io.lines(dir .. "/" .. toc) do
    local line = raw:gsub("\r", "")
    if line ~= "" and not line:match("^#") then
      local chunk, err = loadfile(dir .. "/" .. line:gsub("\\", "/"))
      assert(chunk, err)
      chunk(addonName, nsTable)
    end
  end
end

if PRELOAD then PRELOAD() end
ns = {}
loadAddon(ADDON_DIR, ADDON_NAME .. ".toc", ns, ADDON_NAME)
if not NO_LOGIN then
  mock.fire("ADDON_LOADED", ADDON_NAME)
  mock.fire("PLAYER_LOGIN")
end

-- För run.py: ett meddelande från ett annat konto kommer in.
function deliver(text, sender)
  mock.fire("CHAT_MSG_ADDON", "BYFV", text, "WHISPER", sender)
end
-- Meddelanden som skickats sedan sist, som "mål \2 text" åtskilda av \1 (texten kan innehålla radbrytningar).
function outbox()
  local t = {}
  for i, m in ipairs(bf.take()) do t[i] = tostring(m.target) .. "\2" .. m.text end
  return table.concat(t, "\1")
end
