local grid = require("core.grid")

local M = {}

M.SUPPORTED_PLANETS = { nauvis = true, vulcanus = true, gleba = true }

-- 해금된 것 중 점수가 가장 큰 것, 없으면 원형 중 가장 작은 것이다 → 해금 검사가 다음에 연구할 기술을 알린다.
function M.pick(list, enabled)
  local names = {}
  for i, c in ipairs(list) do names[i] = c end
  table.sort(names, function(x, y) return x.name < y.name end)
  local best, low
  for _, c in ipairs(names) do
    if enabled[c.name] and (not best or c.score > best.score) then best = c end
    if not low or c.score < low.score then low = c end
  end
  return best or low
end

function M.day_fractions(day)
  local ramps = (day.evening - day.dusk) + (day.dawn - day.morning)
  local a = 1 - (day.dawn - day.dusk) + ramps / 2
  local d = a * (day.morning - day.evening) + a * a * ramps / 2
  return a, d
end

function M.accumulators_needed(input, panels)
  local a, d = M.day_fractions(input.day)
  local p = panels * input.panel.power * input.solar
  local acc = input.accumulator
  local n = math.max(d * p * input.day.ticks / acc.buffer, a * p / acc.output, (1 - a) * p / acc.input)
  return math.ceil(n - 1e-9)
end

local function first_locked(input)
  for _, name in ipairs({ input.panel.name, input.accumulator.name, input.power_pole.name }) do
    if not input.enabled[name] then return { code = "locked", tech = input.unlocked_by[name] } end
  end
end

local function frame(pole, L)
  local s = pole.size
  local q = math.max(1, math.min(math.floor(2 * pole.supply), math.floor(pole.wire)))
  local b = math.floor((q - s) / 2)
  local n = math.floor((L - b - s) / q) + 1
  return { s = s, q = q, b = b, n = n, R = math.min(n * q, L) }
end

local function segments(g)
  local out, top = {}, 0
  for j = 0, g.n - 1 do
    local band = g.b + g.q * j
    out[#out + 1] = { top = top, h = band - top }
    top = band + g.s
  end
  out[#out + 1] = { top = top, h = g.R - top }
  return out
end

local function band_xs(g, aw)
  local xs, from = {}, 0
  for i = 0, g.n do
    local to = i < g.n and g.b + g.q * i or g.R
    for x = from, to - aw, aw do xs[#xs + 1] = x end
    from = to + g.s
  end
  return xs
end

local function count(input, g, segs, band)
  local p, a = input.panel, input.accumulator
  local per_panel, per_acc = math.floor(g.R / p.w), math.floor(g.R / a.w)
  local panels, accs = 0, #band * math.floor(g.s / a.h) * g.n
  for _, sg in ipairs(segs) do
    panels = panels + sg.k * per_panel
    accs = accs + math.floor((sg.h - sg.k * p.h) / a.h) * per_acc
  end
  return panels, accs
end

local function choose_rows(input, g, segs, band)
  for _, sg in ipairs(segs) do sg.k = math.max(0, math.floor(sg.h / input.panel.h)) end
  local panels, accs = count(input, g, segs, band)
  while panels > 0 and accs < M.accumulators_needed(input, panels) do
    for i = #segs, 1, -1 do
      local sg = segs[i]
      if sg.k > 0 then
        sg.k = sg.k - 1
        panels, accs = count(input, g, segs, band)
        if panels == 0 or accs >= M.accumulators_needed(input, panels) then break end
      end
    end
  end
  return panels, accs
end

local function build(input, g, segs, band)
  local p, a, pole = input.panel, input.accumulator, input.power_pole
  local entities = {}
  local function add(name, x, y, w, h)
    entities[#entities + 1] = { name = name, x = x, y = y, w = w, h = h, direction = "north" }
  end
  for j = 0, g.n - 1 do
    local y = g.b + g.q * j
    for i = 0, g.n - 1 do add(pole.name, g.b + g.q * i, y, g.s, g.s) end
    for r = 0, math.floor(g.s / a.h) - 1 do
      for _, x in ipairs(band) do add(a.name, x, y + r * a.h, a.w, a.h) end
    end
  end
  for _, sg in ipairs(segs) do
    local y = sg.top
    for _ = 1, sg.k do
      for x = 0, g.R - p.w, p.w do add(p.name, x, y, p.w, p.h) end
      y = y + p.h
    end
    while y + a.h <= sg.top + sg.h do
      for x = 0, g.R - a.w, a.w do add(a.name, x, y, a.w, a.h) end
      y = y + a.h
    end
  end
  return entities
end

function M.generate(input, L)
  if not M.SUPPORTED_PLANETS[input.planet or ""] then
    return nil, { code = "unsupported_planet", planet = input.planet }
  end
  local locked = first_locked(input)
  if locked then return nil, locked end
  local g = frame(input.power_pole, L)
  if g.n <= 0 then return nil, { code = "does_not_fit", reason = "no_panel" } end
  local segs = segments(g)
  local band = band_xs(g, input.accumulator.w)
  local panels, accs = choose_rows(input, g, segs, band)
  if panels == 0 then return nil, { code = "does_not_fit", reason = "no_panel" } end
  local a = M.day_fractions(input.day)
  local capacity = a * panels * input.panel.power * input.solar * 60
  if capacity <= 0 then return nil, { code = "does_not_fit", reason = "no_sun" } end
  local count_needed = math.ceil(input.target * 1e6 / capacity - 1e-9)
  local too_many = grid.too_many_blocks(count_needed)
  if too_many then return nil, too_many end
  local shared = { entities = build(input, g, segs, band) }
  local blocks = {}
  for i = 1, count_needed do blocks[i] = shared end
  return { capacity = capacity, blocks_needed = count_needed, blocks = blocks, panels = panels, accumulators = accs }
end

return M
