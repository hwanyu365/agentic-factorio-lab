local block = require("core.block")

local M = {}

M.SCHEMA = "afl.directive/1"
M.MAX_BYTES = 65536
M.MAX_ACTIONS = 500

local TOP_KEYS = { "schema", "id", "actions" }

-- approval: "button" 은 실행 버튼만으로, "item" 은 항목별 승인이 있어야 실행한다.
M.ACTIONS = {
  place_block = {
    keys = { "surface", "bx", "by", "kind", "per_minute" },
    optional = { "recipe", "resource", "product" },
    target = "empty_block",
    approval = "button",
  },
  place_rails = { keys = { "surface", "blocks" }, target = "grid", approval = "button" },
  mark_upgrade = { keys = { "surface", "bx", "by" }, target = "block", approval = "button" },
  map_pin = { keys = { "surface", "position", "text" }, target = "grid", approval = "button" },
  todo = { keys = { "text" }, approval = "button" },
  alert = { keys = { "text" }, approval = "button" },
  mark_deconstruct = { keys = { "surface", "bx", "by" }, target = "block", approval = "item" },
}

local KIND_KEY = { production = "recipe", mining = "resource" }
local KIND_EXTRA = { production = { product = true } }

-- 사유는 로캘 키다 → 어댑터가 afl-reason 섹션 문구로 바꿔 보여 준다.
M.REASONS = {}
for _, key in ipairs({
  "unknown-key", "missing-key", "wrong-type", "out-of-range", "not-integer", "wrong-value", "unknown-action",
  "kind-mismatch", "no-surface", "no-grid", "no-block", "unsupported-planet", "block-exists", "too-large",
  "bad-json", "too-many-actions", "not-approved", "no-handler",
}) do M.REASONS[key] = true end

local function fail(path, reason, value)
  return nil, { path = path, reason = reason, value = value }
end

local function is_array(t)
  if type(t) ~= "table" then return false end
  local n = 0
  for _ in pairs(t) do n = n + 1 end
  for i = 1, n do
    if t[i] == nil then return false end
  end
  return true
end

local function is_object(t)
  if type(t) ~= "table" then return false end
  for k in pairs(t) do
    if type(k) ~= "string" then return false end
  end
  return true
end

local function set_of(...)
  local s = {}
  for _, list in ipairs({ ... }) do
    for _, k in ipairs(list) do s[k] = true end
  end
  return s
end

-- pairs 순서는 실행마다 달라질 수 있다 → 같은 지시서가 늘 같은 첫 오류를 내도록 정렬한다.
local function sorted_keys(t)
  local keys = {}
  for k in pairs(t) do keys[#keys + 1] = k end
  table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
  return keys
end

local function check_keys(t, path, required, allowed)
  for _, k in ipairs(sorted_keys(t)) do
    if not allowed[k] then return fail(path .. "." .. tostring(k), "unknown-key") end
  end
  for _, k in ipairs(required) do
    if t[k] == nil then return fail(path .. "." .. k, "missing-key") end
  end
  return true
end

local function check_string(v, path, max)
  if type(v) ~= "string" then return fail(path, "wrong-type") end
  if #v < 1 or #v > max then return fail(path, "out-of-range") end
  return true
end

local function check_int(v, path)
  if type(v) ~= "number" then return fail(path, "wrong-type") end
  if v ~= math.floor(v) then return fail(path, "not-integer") end
  if v < -10000 or v > 10000 then return fail(path, "out-of-range") end
  return true
end

local COORD_KEYS = { "bx", "by" }
local COORD_ALLOWED = set_of(COORD_KEYS)
local POSITION_KEYS = { "x", "y" }
local POSITION_ALLOWED = set_of(POSITION_KEYS)

local PARAMS = {
  surface = function(v, path) return check_string(v, path, 64) end,
  bx = check_int,
  by = check_int,
  kind = function(v, path)
    if type(v) ~= "string" then return fail(path, "wrong-type") end
    if not KIND_KEY[v] then return fail(path, "out-of-range") end
    return true
  end,
  recipe = function(v, path) return check_string(v, path, 64) end,
  resource = function(v, path) return check_string(v, path, 64) end,
  product = function(v, path) return check_string(v, path, 64) end,
  per_minute = function(v, path)
    if type(v) ~= "number" then return fail(path, "wrong-type") end
    if not (v > 0 and v <= 1000000) then return fail(path, "out-of-range") end
    return true
  end,
  blocks = function(v, path)
    if not is_array(v) then return fail(path, "wrong-type") end
    if #v < 1 or #v > 100 then return fail(path, "out-of-range") end
    for i, b in ipairs(v) do
      local bp = path .. "[" .. i .. "]"
      if not is_object(b) then return fail(bp, "wrong-type") end
      local ok, err = check_keys(b, bp, COORD_KEYS, COORD_ALLOWED)
      if not ok then return nil, err end
      for _, k in ipairs(COORD_KEYS) do
        ok, err = check_int(b[k], bp .. "." .. k)
        if not ok then return nil, err end
      end
    end
    return true
  end,
  position = function(v, path)
    if not is_object(v) then return fail(path, "wrong-type") end
    local ok, err = check_keys(v, path, POSITION_KEYS, POSITION_ALLOWED)
    if not ok then return nil, err end
    for _, k in ipairs(POSITION_KEYS) do
      if type(v[k]) ~= "number" then return fail(path .. "." .. k, "wrong-type") end
      if not (v[k] >= -1000000 and v[k] <= 1000000) then return fail(path .. "." .. k, "out-of-range") end
    end
    return true
  end,
  text = function(v, path) return check_string(v, path, 200) end,
}

local function check_top(d)
  local ok, err = check_keys(d, "", TOP_KEYS, set_of(TOP_KEYS))
  if not ok then
    err.path = err.path:sub(2)
    return nil, err
  end
  if d.schema ~= M.SCHEMA then return fail("schema", "wrong-value") end
  ok, err = check_string(d.id, "id", 64)
  if not ok then return nil, err end
  if not is_array(d.actions) then return fail("actions", "wrong-type") end
  if #d.actions < 1 then return fail("actions", "out-of-range") end
  return true
end

local function check_type(action, path)
  if not is_object(action) then return fail(path, "wrong-type") end
  local t = action.type
  if t == nil then return fail(path .. ".type", "missing-key") end
  if type(t) ~= "string" then return fail(path .. ".type", "wrong-type") end
  if not M.ACTIONS[t] then return fail(path .. ".type", "unknown-action", t) end
  return true
end

local function check_params(action, path)
  local spec = M.ACTIONS[action.type]
  local optional = spec.optional or {}
  local ok, err = check_keys(action, path, spec.keys, set_of({ "type" }, spec.keys, optional))
  if not ok then return nil, err end
  for _, k in ipairs(spec.keys) do
    ok, err = PARAMS[k](action[k], path .. "." .. k)
    if not ok then return nil, err end
  end
  if action.kind then
    local want = KIND_KEY[action.kind]
    local extra = KIND_EXTRA[action.kind] or {}
    for _, k in ipairs(optional) do
      if k ~= want and not extra[k] and action[k] ~= nil then return fail(path .. "." .. k, "kind-mismatch") end
    end
    if action[want] == nil then return fail(path .. "." .. want, "missing-key") end
    ok, err = PARAMS[want](action[want], path .. "." .. want)
    if not ok then return nil, err end
    for _, k in ipairs(optional) do
      if extra[k] and action[k] ~= nil then
        ok, err = PARAMS[k](action[k], path .. "." .. k)
        if not ok then return nil, err end
      end
    end
  end
  return true
end

local function block_entry(surface, bx, by)
  local column = surface.blocks and surface.blocks[bx]
  return column and column[by]
end

local function check_target(action, path, ctx)
  local target = M.ACTIONS[action.type].target
  if not target then return true end
  local surface = ctx.surfaces[action.surface]
  if not surface then return fail(path, "no-surface") end
  if not surface.has_grid then return fail(path, "no-grid") end
  if target == "block" and not block_entry(surface, action.bx, action.by) then
    return fail(path, "no-block")
  end
  if target == "empty_block" then
    if not block.SUPPORTED_PLANETS[surface.planet or ""] then return fail(path, "unsupported-planet") end
    if block_entry(surface, action.bx, action.by) then return fail(path, "block-exists") end
    -- 같은 지시서의 앞 동작이 채울 블록도 이미 찬 블록으로 본다.
    local claimed = ctx.claimed[action.surface] or {}
    ctx.claimed[action.surface] = claimed
    claimed[action.bx] = claimed[action.bx] or {}
    if claimed[action.bx][action.by] then return fail(path, "block-exists") end
    claimed[action.bx][action.by] = true
  end
  return true
end

function M.check_raw(raw, parse)
  if type(raw) ~= "string" then return fail("", "wrong-type") end
  if #raw > M.MAX_BYTES then return fail("", "too-large") end
  local d = parse(raw)
  if d == nil then return fail("", "bad-json") end
  return d
end

function M.check(d, ctx)
  if not is_object(d) then return fail("", "wrong-type") end
  if is_array(d.actions) and #d.actions > M.MAX_ACTIONS then return fail("actions", "too-many-actions") end
  local ok, err = check_top(d)
  if not ok then return nil, err end
  local state = { surfaces = ctx.surfaces, claimed = {} }
  for _, step in ipairs({ check_type, check_params, check_target }) do
    for i, action in ipairs(d.actions) do
      ok, err = step(action, "actions[" .. i .. "]", state)
      if not ok then return nil, err end
    end
  end
  return true
end

local function preview(d)
  local items = {}
  for i, a in ipairs(d.actions) do
    items[i] = {
      index = i, type = a.type, surface = a.surface, bx = a.bx, by = a.by, approval = M.ACTIONS[a.type].approval,
      kind = a.kind, recipe = a.recipe, resource = a.resource, product = a.product, per_minute = a.per_minute,
      count = a.blocks and #a.blocks, text = a.text, position = a.position and { x = a.position.x, y = a.position.y },
    }
  end
  return items
end

-- 붙여넣기·UDP 두 입력 경로가 모두 이 함수를 지나야 경로마다 허용 범위가 갈리지 않는다.
function M.inspect(raw, parse, ctx)
  local d, err = M.check_raw(raw, parse)
  if d == nil then return { ok = false, error = err } end
  local ok
  ok, err = M.check(d, ctx)
  if not ok then return { ok = false, error = err } end
  return { ok = true, directive = d, preview = preview(d) }
end

return M
