local validate = require("directive.validate")
local notice = require("core.notice")
local unlock = require("core.unlock")

local M = {}

M.TODO_MAX = 50

local function own_blocks(map, force, view)
  local out = {}
  for bx, column in pairs(map or {}) do
    for by, entry in pairs(column) do
      if entry.force == force then
        out[bx] = out[bx] or {}
        out[bx][by] = view and view(entry) or entry
      end
    end
  end
  return out
end

function M.context(surfaces, force)
  local out = {}
  for _, s in ipairs(surfaces) do
    out[s.name] = { planet = s.planet, has_grid = s.grid ~= nil, blocks = own_blocks(s.blocks, force) }
  end
  return { surfaces = out }
end

local function block_view(entry)
  local r = entry.request or {}
  local inputs
  if entry.kind == "power" or entry.kind == "nuclear" then
    inputs = { mw = r.target }
  elseif entry.kind == "depot" then
    inputs = { trains = r.target }
  else
    inputs = { per_minute = r.target }
    if entry.kind == "mining" then
      inputs.resource = r.resource
    else
      inputs.recipe, inputs.product = r.recipe, r.product
    end
  end
  return { kind = entry.kind, inputs = inputs, status = entry.state }
end

function M.export_surfaces(surfaces, force)
  local out = {}
  for _, s in ipairs(surfaces) do
    if s.grid or s.planet then
      out[#out + 1] = {
        index = s.index, name = s.name, planet = s.planet, grid = s.grid,
        blocks = own_blocks(s.blocks, force, block_view), production = s.production,
      }
    end
  end
  return out
end

function M.reason_text(result)
  local r = result.reason
  if r == nil then return "" end
  if result.notice then return notice.localise(result.notice) end
  if validate.REASONS[r] then return { "afl-reason." .. r } end
  return tostring(r)
end

function M.add_todo(list, text, tick)
  list[#list + 1] = { text = text, tick = tick }
  while #list > M.TODO_MAX do table.remove(list, 1) end
  return list
end

function M.clear_todos() return {} end

function M.production(inputs, outputs, flow)
  local out = {}
  local function put(names, category, field)
    for name in pairs(names) do
      local v = flow(name, category)
      if v and v > 0 then
        out[name] = out[name] or {}
        out[name][field] = v
      end
    end
  end
  put(inputs, "input", "produced")
  put(outputs, "output", "consumed")
  return out
end

local function sorted_where(t, field)
  local out = {}
  for name, v in pairs(t) do
    if v[field] then out[#out + 1] = name end
  end
  table.sort(out)
  return out
end

function M.unlocked(recipes, technologies)
  local names = {}
  for name, r in pairs(recipes) do
    if unlock.crafts(r) then names[#names + 1] = name end
  end
  table.sort(names)
  return { recipes = names, technologies = sorted_where(technologies, "researched") }
end

-- 미리보기 번호는 실행 버튼에 실린다 → 실행 전에 다른 지시서로 바뀌었으면 화면의 승인 체크를 새 지시서에 쓰지 않는다.
function M.pend(p, directive, preview, source)
  p.directive_seq = (p.directive_seq or 0) + 1
  p.directive = { directive = directive, preview = preview, source = source, seq = p.directive_seq }
  return p.directive_seq
end

function M.drop(p)
  p.directive = nil
end

function M.take(p, seq)
  local d = p.directive
  if not d or d.seq ~= seq then return nil end
  p.directive = nil
  return d
end

function M.udp_receiver(player_index, lookup, enabled)
  if player_index == 0 then return nil end
  local player = lookup(player_index)
  if player and player.valid and enabled(player) then return player end
  return nil
end

local GHOSTS = { ["entity-ghost"] = true, ["tile-ghost"] = true }

local function inside(area, p)
  return p.x >= area.left_top.x and p.x < area.right_bottom.x and p.y >= area.left_top.y and p.y < area.right_bottom.y
end

function M.deconstruct_targets(entities, area, force)
  local destroy, order = {}, {}
  for _, e in ipairs(entities) do
    if e.force == force and inside(area, e.position) then
      if GHOSTS[e.type] then
        destroy[#destroy + 1] = e
      elseif e.prototype.is_building then
        order[#order + 1] = e
      end
    end
  end
  return destroy, order
end

return M
