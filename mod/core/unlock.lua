local grid = require("core.grid")

local M = {}

function M.best(tier, enabled, fits)
  local best
  for _, name in ipairs(tier) do
    if enabled[name] and (not fits or fits(name)) then best = name end
  end
  return best
end

function M.best_pole(poles, enabled)
  local best
  for _, p in ipairs(poles) do
    if p.size == 1 and enabled[p.name] and (not best or p.supply > best.supply) then best = p end
  end
  return best
end

local function rank(tier, name)
  for i, n in ipairs(tier) do if n == name then return i end end
end

function M.upgrade_candidates(rec, tiers, enabled, fits)
  local out = {}
  local roles = {}
  for role in pairs(rec.level) do roles[#roles + 1] = role end
  table.sort(roles)
  for _, role in ipairs(roles) do
    local tier, current = tiers[role], rec.level[role]
    local best = tier and M.best(tier, enabled, fits and function(name) return fits(role, name) end)
    if best and rank(tier, best) > rank(tier, current) then
      out[#out + 1] = {
        role = role,
        from = current,
        to = best,
        rate_before = rec.rates[current] and rec.machines * rec.rates[current],
        rate_after = rec.rates[best] and rec.machines * rec.rates[best],
      }
    end
  end
  return out
end

function M.marks(rec)
  return rec.marks or {}
end

-- 계획 목록은 같은 계획으로 놓은 블록들이 함께 쓴다 → 바꾸기 전에 이 블록 몫을 복사한다.
local function own_copy(list)
  local out = {}
  for i, p in ipairs(list) do
    local c = {}
    for k, v in pairs(p) do c[k] = v end
    out[i] = c
  end
  return out
end

function M.approve(rec, candidates, is_built)
  local marks = {}
  rec.entities = own_copy(rec.entities)
  rec.index = nil
  for _, c in ipairs(candidates) do
    for _, p in ipairs(rec.entities) do
      if p.name == c.from then
        marks[#marks + 1] = { position = { x = p.x + p.w / 2, y = p.y + p.h / 2 }, from = c.from, to = c.to }
        p.name = c.to
      end
    end
    rec.level[c.role] = c.to
  end
  rec.marks = marks
  rec.state, rec.built = grid.block_state(rec.entities, rec.origin, is_built)
  return marks
end

return M
