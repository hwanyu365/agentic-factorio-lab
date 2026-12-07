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
    id = "start", techs = { "steam-power", "electronics" },
    items = { { name = "iron-plate", target = 30 }, { name = "copper-plate", target = 15 } },
  },
  {
    id = "power", techs = { "automation-science-pack", "automation" },
    items = { { name = "automation-science-pack", target = 5 } },
  },
  {
    id = "logistics", techs = { "logistic-science-pack", "steel-processing", "electric-mining-drill" },
    items = { { name = "automation-science-pack", target = 30 }, { name = "logistic-science-pack", target = 30 } },
  },
  {
    id = "oil",
    techs = { "oil-processing", "plastics", "advanced-circuit", "sulfur-processing", "chemical-science-pack" },
    items = { { name = "chemical-science-pack", target = 30 } },
  },
  { id = "rail", techs = { "railway", "automated-rail-transportation" }, items = {} },
  { id = "robots", techs = { "construction-robotics", "solar-energy", "electric-energy-accumulators" }, items = {} },
  { id = "science", techs = { "production-science-pack", "utility-science-pack" }, items = each_science(60) },
  { id = "megabase", techs = {}, items = each_science(1000) },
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

function M.evaluate(researched, production)
  local count = #M.STAGES
  for i, stage in ipairs(M.STAGES) do
    local goals, all = goals_of(stage, researched, production)
    if not all or i == count then
      return { index = i, stage = stage.id, count = count, complete = all, goals = goals }
    end
  end
end

local function mark(done) return { done and "afl-progress.done" or "afl-progress.todo" } end

function M.view(result)
  local goals = {}
  for i, g in ipairs(result.goals) do
    if g.kind == "tech" then
      goals[i] = { "afl-progress.goal-tech", mark(g.done), { "technology-name." .. g.name } }
    else
      goals[i] = { "afl-progress.goal-item", mark(g.done), { "item-name." .. g.name }, math.floor(g.current), g.target }
    end
  end
  local title = result.complete and "afl-progress.title-complete" or "afl-progress.title"
  return {
    title = { title, result.index, result.count, { "afl-progress.stage-" .. result.stage } },
    goals = goals,
    hint = { "afl-progress.hint-" .. result.stage },
  }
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

return M
