local M = {}

local function flatten(v, out)
  if type(v) ~= "table" then
    out[#out + 1] = type(v) .. ":" .. tostring(v)
    return
  end
  local keys = {}
  for k in pairs(v) do keys[#keys + 1] = k end
  table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
  out[#out + 1] = "{"
  for _, k in ipairs(keys) do
    out[#out + 1] = tostring(k) .. "="
    flatten(v[k], out)
  end
  out[#out + 1] = "}"
end

function M.key(parts)
  local out = {}
  flatten(parts, out)
  return table.concat(out, "\0")
end

-- 직전 하나만 둔다 → 같은 요청을 이어 누르는 경우(계산 → 커서·배치)만 노린다.
function M.get(cache, key, make)
  if cache.key == key then return cache.value end
  local value, err = make()
  if value == nil then return nil, err end
  cache.key, cache.value = key, value
  return value
end

return M
