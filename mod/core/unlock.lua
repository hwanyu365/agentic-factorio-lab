local grid = require("core.grid")

local M = {}

function M.crafts(r)
  if not r.enabled or r.hidden or r.parameter then return false end
  for _, c in ipairs(r.categories or {}) do
    if c == "recycling" then return false end
  end
  return true
end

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

-- 같은 성능 값끼리는 이름이 앞선 것을 높은 등급으로 둔다 → 생성 때 고르는 규칙과 같은 건물이 가장 높다.
function M.tier(list, current)
  local cur
  for _, c in ipairs(list) do if c.name == current then cur = c end end
  if not (cur and cur.group) then return { current } end
  local same = {}
  for _, c in ipairs(list) do
    local fits = c.type == cur.type and c.group == cur.group and c.w == cur.w and c.h == cur.h
    if fits and (c == cur or c.score ~= cur.score) then same[#same + 1] = c end
  end
  table.sort(same, function(a, b)
    if a.score ~= b.score then return a.score < b.score end
    return a.name > b.name
  end)
  local out = {}
  for i, c in ipairs(same) do out[i] = c.name end
  return out
end

function M.level_key(prefix, level)
  local roles = {}
  for role in pairs(level) do roles[#roles + 1] = role end
  table.sort(roles)
  local parts = { prefix }
  for _, role in ipairs(roles) do parts[#parts + 1] = role .. "=" .. tostring(level[role]) end
  return table.concat(parts, "|")
end

function M.refusal(candidates, busy)
  if #candidates == 0 then return { code = "no_upgrade" } end
  if busy then return { code = "job_running" } end
end

function M.newly_upgradable(rows, unlocked)
  local n = 0
  for _, r in ipairs(rows) do
    for _, c in ipairs(r.candidates) do
      if unlocked[c.to] then
        n = n + 1
        break
      end
    end
  end
  return n
end

function M.rows(map, force, candidates_of)
  local out = {}
  for bx, column in pairs(map) do
    for by, entry in pairs(column) do
      if entry.force == force then
        local c = candidates_of(entry)
        if #c > 0 then out[#out + 1] = { bx = bx, by = by, candidates = c } end
      end
    end
  end
  table.sort(out, function(a, b)
    if a.by ~= b.by then return a.by < b.by end
    return a.bx < b.bx
  end)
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
        marks[#marks + 1] = {
          position = { x = p.x + p.w / 2, y = p.y + p.h / 2 }, from = c.from, to = c.to, type = p.type,
        }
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
