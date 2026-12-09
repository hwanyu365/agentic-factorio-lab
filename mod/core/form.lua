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

local UNITS = { mining = "mining-rate", power = "mw", nuclear = "mw", depot = "trains" }

function M.target_error(kind, target)
  if target == nil and kind == "mining" then return nil end
  if not target or target <= 0 then return { code = "bad_target" } end
  return nil
end

function M.target_unit(kind)
  return UNITS[kind] or "rate"
end

function M.delivery_enabled(kind)
  return kind ~= "mining"
end

function M.delivery_tip(kind)
  return M.delivery_enabled(kind) and "afl-gui.delivery-tip" or "afl-gui.delivery-mining"
end

-- 채굴은 결과 제공이 유령뿐이라 커서여도 배치 블록 선택 도구를 준다.
function M.place_cursor(kind, cursor)
  return cursor and kind ~= "mining"
end

function M.place_keys(kind, cursor)
  local key = M.place_cursor(kind, cursor) and "afl-gui.place-cursor" or "afl-gui.place-ghost"
  return key, key .. "-tip"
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

-- 라벨은 리치 텍스트 태그를 해석하므로 승인 판단 자리에서 지시서 문자열이 태그를 열지 못하게 한다.
local function plain(s)
  return (s:gsub("%[", "［"))
end

local function icon(kind, name)
  if name:match("^[%w%-_]+$") then return "[" .. kind .. "=" .. name .. "]" end
  return plain(name)
end

local ICONS = { { "recipe", "recipe" }, { "resource", "entity" }, { "product", "fluid" } }

function M.directive_item(item)
  local head = item.index .. ". " .. item.type
  if item.surface then head = head .. " " .. plain(item.surface) end
  if item.bx then head = head .. " (" .. item.bx .. ", " .. item.by .. ")" end
  if item.position then head = head .. " (" .. num(item.position.x) .. ", " .. num(item.position.y) .. ")" end
  if item.text then head = head .. ": " .. plain(item.text) end
  for _, f in ipairs(ICONS) do
    if item[f[1]] then head = head .. " " .. icon(f[2], item[f[1]]) end
  end
  if item.per_minute then return { "", head .. " ", { "afl-gui.directive-rate", num(item.per_minute) } } end
  if item.count then return { "", head .. " ", { "afl-gui.directive-blocks", item.count } } end
  return { "", head }
end

return M
