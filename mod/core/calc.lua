local M = {}

function M.product_amount(p)
  local a = p.amount or ((p.amount_min + p.amount_max) / 2)
  local shared = p.shared_probability
  local width = shared and (shared.max - shared.min) or 1
  return a * (p.independent_probability or 1) * width
end

local function result_amount(recipe)
  return recipe.results[1].amount
end

function M.productivity(machine, research_prod)
  return (machine.base_productivity or 0) + (research_prod or 0)
end

function M.machine_rate(recipe, machine, research_prod)
  return 60 * machine.speed / recipe.energy * result_amount(recipe) * (1 + M.productivity(machine, research_prod))
end

function M.ingredient_rates(recipe, machine, research_prod, output)
  local out = {}
  local per_craft = result_amount(recipe) * (1 + M.productivity(machine, research_prod))
  for _, ing in ipairs(recipe.ingredients) do
    out[ing.name] = output * ing.amount / per_craft
  end
  return out
end

function M.ingredient_lines(recipe, machine, research_prod, output)
  local rates = M.ingredient_rates(recipe, machine, research_prod, output)
  local kind = {}
  for _, ing in ipairs(recipe.ingredients) do kind[ing.name] = ing.type == "fluid" and "fluid" or "item" end
  local names = {}
  for name in pairs(rates) do names[#names + 1] = name end
  table.sort(names)
  local out = {}
  for _, name in ipairs(names) do
    out[#out + 1] = { icon = "[" .. kind[name] .. "=" .. name .. "]", rate = rates[name] }
  end
  return out
end

function M.plan(recipe, machine, target, ctx)
  if not ctx.enabled[recipe.name] then
    return nil, { code = "locked", tech = ctx.unlocked_by[recipe.name] }
  end
  local per_machine = M.machine_rate(recipe, machine, ctx.research_prod)
  return {
    per_machine = per_machine,
    machines = math.ceil(target / per_machine),
    ingredients = M.ingredient_rates(recipe, machine, ctx.research_prod, target),
  }
end

return M
