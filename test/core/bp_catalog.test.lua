local lu = require("luaunit")
local catalog = require("core.bp_catalog")
local keys = require("blueprints.index").order

TestBpCatalog = {}

TestBpCatalog["test TC#637 목록의 모든 키가 항목을 돌려주고 없는 키는 nil 이다"] = function()
  lu.assertTrue(#keys > 0)
  for _, key in ipairs(keys) do
    local e = catalog.get(key)
    lu.assertNotNil(e, key)
    lu.assertEquals(e.key, key)
    lu.assertNotNil(e.kind, key)
    lu.assertStrContains(e.source.url, "https://factorioprints.com/view/")
    lu.assertEquals(e.string:sub(1, 1), "0", key)
    lu.assertTrue(e.info.min.x <= e.info.max.x and e.info.min.y <= e.info.max.y, key)
    local n = 0
    for _, c in pairs(e.info.counts) do n = n + c end
    lu.assertTrue(n > 0, key)
    lu.assertEquals(e.info.counts["train-stop"] or 0, #e.info.stops, key)
    for _, s in ipairs(e.info.stops) do
      lu.assertEquals(type(s.name), "string", key)
      lu.assertEquals(s.dir % 4, 0, key)
    end
  end
  lu.assertNil(catalog.get("no_such_blueprint"))
  lu.assertNil(catalog.get("order"))
  lu.assertNil(catalog.get("entries"))
end

TestBpCatalog["test TC#638 채굴 기지 4종은 채굴기 200대·정거장을 갖고 격자 조각은 절대 맞춤이다"] = function()
  local mines = catalog.list("mining")
  local ores = {}
  for _, e in ipairs(mines) do
    ores[#ores + 1] = e.variant
    lu.assertEquals(#e.info.drills, 200, e.key)
    lu.assertEquals(e.info.counts["electric-mining-drill"], 200, e.key)
    lu.assertTrue(#e.info.stops >= 1, e.key)
    lu.assertNil(e.info.snap, e.key)
  end
  table.sort(ores)
  lu.assertEquals(ores, { "coal", "copper-ore", "iron-ore", "stone" })
  local cells = catalog.list("city_cell")
  lu.assertEquals(#cells, 3)
  for _, e in ipairs(cells) do
    local s = e.info.snap
    lu.assertEquals({ s.w, s.h, s.absolute, s.rel.x, s.rel.y }, { 182, 182, true, -8, -22 }, e.key)
  end
  lu.assertEquals(#catalog.get("mixed_6car_1st").info.stops, 1)
  lu.assertEquals(#catalog.get("mixed_3car_3st").info.stops, 3)
  local uturn = catalog.get("mixed_uturn").info
  lu.assertNil(uturn.snap)
  lu.assertEquals(#uturn.stops, 0)
  local s = catalog.get("mixed_straight").info.snap
  lu.assertEquals({ s.w, s.h, s.absolute }, { 14, 14, true })
end

TestBpCatalog["test TC#668 성벽 조각은 성벽·모서리·성문 3개이고 14칸 절대 맞춤이며 성문 조각에만 성문이 있고 방어 조각은 로보포트·포격이다"] = function()
  local walls = catalog.list("city_wall")
  local variants = {}
  for _, e in ipairs(walls) do
    variants[#variants + 1] = e.variant
    local s = e.info.snap
    lu.assertEquals({ s.w, s.h, s.absolute }, { 14, 14, true }, e.key)
    lu.assertTrue((e.info.counts["stone-wall"] or 0) > 0, e.key)
    lu.assertEquals(e.info.counts.gate ~= nil, e.variant == "gate", e.key)
  end
  table.sort(variants)
  lu.assertEquals(variants, { "corner", "gate", "wall" })
  local defense = {}
  for _, e in ipairs(catalog.list("city_defense")) do defense[e.variant] = e.info.counts end
  lu.assertEquals(defense.roboport.roboport, 1)
  lu.assertEquals(defense.artillery["artillery-turret"], 1)
end

TestBpCatalog["test TC#652 광석마다 하역 정거장·열차 일정이 채굴 기지 정거장과 맞물린다"] = function()
  local mines, unloads, trains = {}, {}, {}
  for _, e in ipairs(catalog.list("mining")) do
    for _, s in ipairs(e.info.stops) do
      if s.name ~= "Mining Base Supply" then mines[e.variant] = s.name end
    end
  end
  for _, e in ipairs(catalog.list("unload")) do unloads[e.variant] = e end
  for _, e in ipairs(catalog.list("train")) do trains[e.variant] = e end
  for _, ore in ipairs({ "iron-ore", "copper-ore", "coal", "stone" }) do
    local u = unloads[ore]
    lu.assertNotNil(mines[ore], ore)
    lu.assertEquals(#u.info.stops, 1, ore)
    lu.assertEquals(u.info.stops[1].name, "Main Base " .. mines[ore], ore)
    lu.assertEquals({ u.info.snap.w, u.info.snap.h, u.info.snap.absolute }, { 100, 100, true }, ore)
    lu.assertNil(u.info.counts.locomotive, ore)
    lu.assertNil(u.info.counts["cargo-wagon"], ore)
    lu.assertEquals(trains[ore].info.schedule, { mines[ore], "Main Base " .. mines[ore] }, ore)
  end
end

TestBpCatalog["test TC#704 판 하역 조각은 판 6개·유체 2개이고 정거장 하나에 판·유체 이름이 들고 남은 매개변수가 없다"] = function()
  local fluids = { ["sulfuric-acid"] = true, lubricant = true }
  local got = {}
  for _, e in ipairs(catalog.list("plate_unload")) do
    got[#got + 1] = e.variant
    lu.assertEquals(#e.info.stops, 1, e.key)
    local want = fluids[e.variant] and ("[fluid=" .. e.variant .. "] Fluid Requester [virtual-signal=signal-4]")
      or ("[item=" .. e.variant .. "] Item Requester [virtual-signal=signal-4]")
    lu.assertEquals(e.info.stops[1].name, want, e.key)
    lu.assertEquals(e.info.params, {}, e.key)
  end
  table.sort(got)
  lu.assertEquals(got, {
    "copper-plate", "iron-plate", "lubricant", "plastic-bar", "steel-plate", "stone-brick", "sulfur", "sulfuric-acid",
  })
end

TestBpCatalog["test TC#754 유체 하역 조각은 펌프 12·탱크 16이고 정거장에서 첫 화차까지가 판 하역 조각과 같다"] = function()
  local item = catalog.get("plate_unload_iron")
  for _, key in ipairs({ "fluid_unload_acid", "fluid_unload_lube" }) do
    local e = catalog.get(key)
    lu.assertEquals(e.kind, "plate_unload", key)
    lu.assertEquals(e.info.counts.pump, 12, key)
    lu.assertEquals(e.info.counts["storage-tank"], 16, key)
    lu.assertEquals(e.info.counts["train-stop"], 1, key)
    lu.assertEquals(e.info.wagon, item.info.wagon, key)
  end
end

TestBpCatalog["test TC#761 유체 적재 조각은 황산·윤활유이고 정거장 쪽 펌프 8·탱크 8, 첫 화차 거리가 판 적재 조각과 같다"] = function()
  local item = catalog.get("plate_load_iron")
  local got = {}
  for _, e in ipairs(catalog.list("fluid_load")) do
    got[#got + 1] = e.variant
    lu.assertEquals(#e.info.stops, 1, e.key)
    lu.assertEquals(e.info.stops[1].name, "[fluid=" .. e.variant .. "] Fluid Provider [virtual-signal=signal-4]", e.key)
    lu.assertEquals(e.info.counts.pump, 8, e.key)
    lu.assertEquals(e.info.counts["storage-tank"], 8, e.key)
    lu.assertEquals(e.info.wagon, item.info.wagon, e.key)
  end
  table.sort(got)
  lu.assertEquals(got, { "lubricant", "sulfuric-acid" })
end

TestBpCatalog["test TC#765 유체 적재·하역 조각은 탱크가 회로선으로 정거장까지 이어진다"] = function()
  local fluids = { "fluid_unload_acid", "fluid_unload_lube" }
  for _, e in ipairs(catalog.list("fluid_load")) do fluids[#fluids + 1] = e.key end
  lu.assertEquals(#fluids, 4)
  for _, key in ipairs(fluids) do lu.assertTrue(catalog.get(key).info.tanks_wired, key) end
end

TestBpCatalog["test TC#709 판 적재 조각은 판 6개이고 정거장 하나에 판 이름이 들고 남은 매개변수가 없다"] = function()
  local got = {}
  for _, e in ipairs(catalog.list("plate_load")) do
    got[#got + 1] = e.variant
    lu.assertEquals(#e.info.stops, 1, e.key)
    lu.assertEquals(e.info.stops[1].name, "[item=" .. e.variant .. "] Item Provider [virtual-signal=signal-4]", e.key)
    lu.assertEquals(e.info.params, {}, e.key)
  end
  table.sort(got)
  lu.assertEquals(got, { "copper-plate", "iron-plate", "plastic-bar", "steel-plate", "stone-brick", "sulfur" })
end

TestBpCatalog["test TC#716 판 하역·적재 조각에는 터보 벨트가 없다"] = function()
  local turbo = {}
  for _, kind in ipairs({ "plate_load", "plate_unload" }) do
    for _, e in ipairs(catalog.list(kind)) do
      for name in pairs(e.info.counts or {}) do
        if name:find("turbo") then turbo[#turbo + 1] = e.key .. ":" .. name end
      end
    end
  end
  lu.assertEquals(turbo, {})
end

TestBpCatalog["test TC#776 과학 모듈 벨트 표는 정수 조합기 표시의 입력·출력 벨트와 품목이다"] = function()
  local function lines(key)
    local out = {}
    for _, b in ipairs(catalog.get(key).info.belts or {}) do
      out[#out + 1] = table.concat(b.items, "+") .. (b.out and ">" or "<")
    end
    table.sort(out)
    return out
  end
  lu.assertEquals(lines("sci_red_tile"), { "automation-science-pack>", "copper-plate<", "iron-plate<" })
  lu.assertEquals(lines("sci_blue_tile"), {
    "advanced-circuit+sulfur<", "chemical-science-pack>", "iron-plate<", "steel-plate<",
  })
  lu.assertEquals(lines("labs_tile"), {})
  for _, b in ipairs(catalog.get("sci_red_tile").info.belts) do
    lu.assertEquals(b.dir % 4, 0)
    lu.assertNotNil(b.name:find("belt"))
    lu.assertEquals(type(b.n), "number")
    lu.assertEquals(b.n % 1, 0)
  end
end
