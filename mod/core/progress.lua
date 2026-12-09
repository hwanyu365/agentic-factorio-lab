local names = require("core.names")

local M = {}

local SCIENCE = {
  "automation-science-pack", "logistic-science-pack", "chemical-science-pack",
  "production-science-pack", "utility-science-pack",
}

local function each_science(target)
  local out = {}
  for i, name in ipairs(SCIENCE) do out[i] = { name = name, target = target } end
  return out
end

M.STAGES = {
  {
    id = "start", tool = "early", how = true, techs = { "steam-power", "electronics" },
    items = { { name = "iron-plate", target = 30 }, { name = "copper-plate", target = 15 } },
  },
  {
    id = "power", tool = "steam", how = true, techs = { "automation-science-pack", "automation" },
    items = { { name = "automation-science-pack", target = 5 } },
  },
  {
    id = "logistics", tool = "bus", how = true,
    techs = { "logistic-science-pack", "steel-processing", "electric-mining-drill" },
    items = { { name = "automation-science-pack", target = 30 }, { name = "logistic-science-pack", target = 30 } },
  },
  {
    id = "oil", tool = "oil", how = true,
    techs = {
      "oil-processing", "plastics", "advanced-circuit", "sulfur-processing", "engine", "chemical-science-pack",
    },
    items = { { name = "chemical-science-pack", target = 30 } },
  },
  {
    id = "robots", tool = "robots", how = true,
    techs = { "construction-robotics", "solar-energy", "electric-energy-accumulators" }, items = {},
  },
  { id = "rail", how = true, techs = { "railway", "automated-rail-transportation" }, items = {} },
  {
    id = "science", tool = "city", how = true, techs = { "production-science-pack", "utility-science-pack" },
    items = each_science(60),
  },
  { id = "megabase", tool = "city", techs = {}, items = each_science(1000) },
}

local function goals_of(stage, researched, production)
  local goals, all = {}, true
  for _, name in ipairs(stage.techs) do
    local done = researched[name] == true
    goals[#goals + 1] = { kind = "tech", name = name, done = done }
    all = all and done
  end
  for _, g in ipairs(stage.items) do
    local current = production[g.name] or 0
    local done = current >= g.target
    goals[#goals + 1] = { kind = "item", name = g.name, target = g.target, current = current, done = done }
    all = all and done
  end
  return goals, all
end

local function first_todo(goals)
  for i, g in ipairs(goals) do
    if not g.done then return i end
  end
end

function M.goals_at(i, researched, production)
  local stage = M.STAGES[i]
  local goals, all = goals_of(stage, researched, production)
  return { stage = stage.id, goals = goals, complete = all, next = first_todo(goals) }
end

function M.evaluate(researched, production)
  local count = #M.STAGES
  for i in ipairs(M.STAGES) do
    local r = M.goals_at(i, researched, production)
    if not r.complete or i == count then
      r.index, r.count = i, count
      return r
    end
  end
end

function M.city_target(i)
  local stage = M.STAGES[i]
  if stage and stage.tool == "city" then return stage.items[1].target end
  for _, s in ipairs(M.STAGES) do
    if s.tool == "city" then return s.items[1].target end
  end
end

function M.city_text(text, auto, target)
  if auto == nil or text ~= auto then return text, auto end
  local want = tostring(target)
  return want, want
end

local function mark(done) return { done and "afl-progress.done" or "afl-progress.todo" } end

function M.view(result, shown)
  shown = shown or result
  local id = M.STAGES[shown.index].id
  local goals, average = {}, nil
  for i, g in ipairs(shown.goals) do
    if g.kind == "tech" then
      goals[i] = { "afl-progress.goal-tech", mark(g.done), names.tech(g.name) }
    else
      goals[i] = { "afl-progress.goal-item", mark(g.done), { "item-name." .. g.name }, math.floor(g.current), g.target }
      average = { "afl-progress.average" }
    end
  end
  local title
  if shown.index ~= result.index then
    title = { "afl-progress.title-view", shown.index, result.count, { "afl-progress.stage-" .. id }, result.index }
  else
    title = { result.complete and "afl-progress.title-complete" or "afl-progress.title", result.index, result.count,
      { "afl-progress.stage-" .. id } }
  end
  local how
  if shown.next and M.STAGES[shown.index].how then
    local g = shown.goals[shown.next]
    how = { "afl-progress.how-" .. id .. "-" .. g.kind .. "-" .. g.name }
  end
  return {
    title = title, goals = goals, average = average, next = shown.next, how = how,
    hint = { "afl-progress.hint-" .. id }, tool = M.STAGES[shown.index].tool, shown = shown.index,
    city_target = M.city_target(shown.index),
  }
end

function M.advance(best, result)
  local level = result.complete and result.count + 1 or result.index
  if best == nil then return nil, level end
  if level <= best then return nil, best end
  if result.complete then return { "afl-progress.advanced-all" }, level end
  local name = { "afl-progress.stage-" .. M.STAGES[result.index].id }
  return { "afl-progress.advanced", result.index, result.count, name }, level
end

function M.hud(result)
  local v = M.view(result)
  return { title = v.title, next = v.next and { "", { "afl-progress.next" }, " ", v.goals[v.next] } }
end

function M.researched(techs)
  local out = {}
  for name, t in pairs(techs) do
    if t.researched then out[name] = true end
  end
  return out
end

function M.production(flow)
  local out = {}
  for _, stage in ipairs(M.STAGES) do
    for _, g in ipairs(stage.items) do
      if out[g.name] == nil then out[g.name] = flow and flow(g.name) or 0 end
    end
  end
  return out
end

local HUD = "afl-hud"

function M.hud_part(name, parent_name)
  return name == HUD or parent_name == HUD
end

return M
