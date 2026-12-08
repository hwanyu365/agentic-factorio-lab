local M = {}

local INPUTS = {
  production = { recipe = true, product = true },
  mining = { resource = true },
}

function M.inputs(kind)
  local out = {}
  for key in pairs(INPUTS[kind] or {}) do out[key] = true end
  return out
end

function M.directive_hint(text, results)
  return not results and not (text or ""):find("%S")
end

function M.elem_tip(kind, name, protos)
  local found = name ~= nil and protos[kind] and protos[kind][name]
  if found then return { type = kind, name = name } end
end

local function num(v)
  if v == math.floor(v) then return string.format("%d", v) end
  -- %.2f 의 반올림은 C 라이브러리마다 달라 경계값(0.125)이 플랫폼마다 다르게 나온다 → 먼저 반올림한다.
  local s = string.format("%.2f", math.floor(v * 100 + 0.5) / 100):gsub("0+$", ""):gsub("%.$", "")
  if s == "-0" then return "0" end
  return s
end

-- 지시서 문자열이 태그를 닫고 다른 태그를 열지 못하게 식별자 글자 이름만 아이콘 태그로 감싼다.
local function icon(kind, name)
  if name:match("^[%w%-_]+$") then return "[" .. kind .. "=" .. name .. "]" end
  return name
end

local SOURCE = { production = { "recipe", "recipe" }, mining = { "resource", "entity" } }

function M.directive_item(item)
  local head = item.index .. ". " .. item.type
  if item.surface then head = head .. " " .. item.surface end
  if item.bx then head = head .. " (" .. item.bx .. ", " .. item.by .. ")" end
  if item.position then head = head .. " (" .. num(item.position.x) .. ", " .. num(item.position.y) .. ")" end
  if item.text then head = head .. ": " .. item.text end
  local source = SOURCE[item.kind]
  if source and item[source[1]] then head = head .. " " .. icon(source[2], item[source[1]]) end
  if item.product then head = head .. " " .. icon("fluid", item.product) end
  if item.per_minute then return { "", head .. " ", { "afl-gui.directive-rate", num(item.per_minute) } } end
  if item.count then return { "", head .. " ", { "afl-gui.directive-blocks", item.count } } end
  return { "", head }
end

return M
