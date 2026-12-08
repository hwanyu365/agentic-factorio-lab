local lu = require("luaunit")
local window = require("core.window")

TestWindow = {}

TestWindow["test TC#446 창 위 끝 아래 남은 높이로 탭 내용 최대 높이를 줄이고 모자라면 창을 올린다"] = function()
  local function fit(height, scale, top) return { window.fit(height, scale, top) } end
  lu.assertEquals(window.MAX_HEIGHT, 520)
  lu.assertEquals(fit(900, 1, 0), { 520, 0 })
  lu.assertEquals(fit(900, 1, 220), { 520, 220 })
  lu.assertEquals(fit(900, 1, 360), { 380, 360 })
  lu.assertEquals(fit(900, 1, 440), { 300, 440 })
  lu.assertEquals(fit(900, 1, 700), { 300, 440 })
  lu.assertEquals(fit(900, 1.5, 300), { 300, 210 })
  lu.assertEquals(fit(1800, 2, 400), { 520, 400 })
  lu.assertEquals(fit(1800, 2, 900), { 300, 880 })
  lu.assertEquals(fit(900, 1, -40), { 520, 0 })
  lu.assertEquals(fit(400, 1, 100), { 300, 0 })
  lu.assertEquals(fit(901, 1, 361), { 380, 361 })
  lu.assertEquals(fit(900, 1.25, 500), { 300, 325 })
end
