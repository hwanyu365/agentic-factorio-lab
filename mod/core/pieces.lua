local M = {}

-- 위치를 문자열로 바꾸지 않고 숫자 그대로 키로 쓴다 → 조각마다 드는 숫자 서식 비용이 철도 선택 틱의 큰 몫이다 (NFR#4).
function M.set(list)
  local set = {}
  for _, e in ipairs(list) do
    local by_dir = set[e.name] or {}
    set[e.name] = by_dir
    local by_x = by_dir[e.direction] or {}
    by_dir[e.direction] = by_x
    local by_y = by_x[e.position.x] or {}
    by_x[e.position.x] = by_y
    by_y[e.position.y] = true
  end
  return set
end

function M.has(set, name, position, direction)
  local by_dir = set[name]
  local by_x = by_dir and by_dir[direction]
  local by_y = by_x and by_x[position.x]
  return by_y ~= nil and by_y[position.y] == true
end

function M.missing(items, set, direction_of)
  local out = {}
  for _, it in ipairs(items) do
    local dir = direction_of and direction_of(it.direction) or it.direction
    if not M.has(set, it.name, it.position, dir) then out[#out + 1] = it end
  end
  return out
end

return M
