local M = {}

M.MAX_HEIGHT = 520
M.MIN_HEIGHT = 300
-- 그려진 창 높이를 읽는 API 가 없다 → 제목줄·탭 줄·여백·진행 메시지 줄을 고정 여유로 둔다.
local CHROME = 160

function M.fit(height, scale, top)
  top = math.max(top, 0)
  local below = math.floor((height - top) / scale) - CHROME
  if below >= M.MIN_HEIGHT then return math.min(below, M.MAX_HEIGHT), top end
  return M.MIN_HEIGHT, math.max(math.floor(height - (M.MIN_HEIGHT + CHROME) * scale), 0)
end

return M
