"""공개 청사진을 모드 데이터(mod/blueprints/*.lua)로 묶는다.

사용: python tools/bp/bundle.py <factorioprints 원본 JSON 폴더>
원본 JSON 은 factorioprints 의 청사진 페이지 데이터(blueprintString·title 포함)다.
"""
import base64
import json
import math
import re
import os
import sys
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
OUT = os.path.join(ROOT, "mod", "blueprints")


def decode(s):
    return json.loads(zlib.decompress(base64.b64decode(s[1:])).decode("utf-8"))


def encode(obj):
    raw = json.dumps(obj, separators=(",", ":")).encode("utf-8")
    return "0" + base64.b64encode(zlib.compress(raw, 9)).decode("ascii")


def walk(obj, path, out):
    if "blueprint_book" in obj:
        b = obj["blueprint_book"]
        for x in b.get("blueprints", []):
            walk(x, path + [b.get("label", "")], out)
    elif "blueprint" in obj:
        out.append((path, obj))


def find(book, path_part, label, nth=None):
    found = []
    walk(book, [], found)
    hits = [o for p, o in found if o["blueprint"].get("label") == label and (path_part == "" or any(path_part in x for x in p))]
    if nth is not None:
        return hits[nth]
    if len(hits) != 1:
        raise SystemExit("청사진 %r / %r 가 %d 개" % (path_part, label, len(hits)))
    return hits[0]


STRAIGHTS = ("straight-rail", "legacy-straight-rail")


def rail_ends(ents):
    """직교 직선 선로의 끝 가운데 다른 선로와 닿지 않고 선로 범위 가장자리에 있는 것 → 조각을 잇는 자리."""
    ends = {}
    for e in ents:
        if e["name"] not in STRAIGHTS:
            continue
        x, y, d = e["position"]["x"], e["position"]["y"], e.get("direction", 0)
        if d in (0, 8):
            pts = [(x, y - 1, 0), (x, y + 1, 8)]
        elif d in (4, 12):
            pts = [(x - 1, y, 12), (x + 1, y, 4)]
        else:
            continue
        for px, py, out in pts:
            k = (px, py)
            ends[k] = (ends[k][0] + 1, out) if k in ends else (1, out)
    if not ends:
        return []
    xs = [p[0] for p in ends]
    ys = [p[1] for p in ends]
    out = []
    edge = {0: ("y", min(ys)), 4: ("x", max(xs)), 8: ("y", max(ys)), 12: ("x", min(xs))}
    for (x, y), (n, d) in sorted(ends.items()):
        axis, at = edge[d]
        if n == 1 and (x if axis == "x" else y) == at:
            out.append({"x": x, "y": y, "dir": d})
    return out


ROLLING = ("locomotive", "cargo-wagon", "fluid-wagon", "artillery-wagon")


def strip_trains(bp):
    """칸 청사진에 세워 둔 열차는 연료 없이 선로를 막는다 → 열차는 열차 청사진으로만 준다."""
    keep, remap = [], {}
    for e in bp.get("entities", []) or []:
        if e["name"] in ROLLING:
            continue
        remap[e["entity_number"]] = len(keep) + 1
        e["entity_number"] = len(keep) + 1
        keep.append(e)
    bp["entities"] = keep
    bp.pop("schedules", None)
    bp.pop("stock_connections", None)
    if "wires" in bp:
        bp["wires"] = [[remap[w[0]], w[1], remap[w[2]], w[3]] for w in bp["wires"] if w[0] in remap and w[2] in remap]


PARAM = re.compile(r"parameter-[0-9]+")


RICH = {"item": "item", "fluid": "fluid", "virtual": "virtual-signal"}
TAG = re.compile(r"\[(?:item|fluid|virtual-signal)=(parameter-[0-9]+)\]")


def fill(v, params, types=None):
    """매개변수를 값으로 바꾼다. 유체·가상 신호는 서식 태그와 신호 종류도 그 종류로 바꾼다."""
    types = types or {}
    if isinstance(v, str):
        v = TAG.sub(lambda m: "[%s=%s]" % (RICH[types.get(m.group(1), "item")], params.get(m.group(1), m.group(1)))
                    if m.group(1) in params else m.group(0), v)
        return PARAM.sub(lambda m: params.get(m.group(0), m.group(0)), v)
    if isinstance(v, list):
        return [fill(x, params, types) for x in v]
    if isinstance(v, dict):
        out = {k: fill(x, params, types) for k, x in v.items()}
        kind = types.get(v.get("name"))
        if kind and kind != "item":
            out["type"] = kind
        return out
    return v


HANDLERS = ("pump", "steel-chest")


def first_wagon(ents, stop):
    """정거장에서 열차 쪽으로 첫 화차 옆 처리부(펌프·상자) x 범위의 가운데."""
    xs = sorted(e["position"]["x"] for e in ents if e["name"] in HANDLERS)
    if stop is not None:
        sign = 1 if stop.get("direction", 0) == 12 else -1
        xs = sorted((x for x in xs if (x - stop["position"]["x"]) * sign > 0), key=lambda x: (x - stop["position"]["x"]) * sign)
    near = [x for x in xs if abs(x - xs[0]) < 7]
    return (min(near) + max(near)) / 2


def stop_of(ents):
    for e in ents:
        if e["name"] == "train-stop":
            return e


def attach(book, base, spec):
    """정거장 조각에 하역·적재부를 같은 책 결합 조각(like)의 정거장 → 첫 화차 거리로 잇는다."""
    combo = find(book, spec["book"], spec["like"])["blueprint"]["entities"]
    gap = first_wagon(combo, stop_of(combo)) - stop_of(combo)["position"]["x"]
    part = find(book, spec["book"], spec["label"])["blueprint"]
    ents = base["entities"]
    st = stop_of(ents)
    if st.get("direction", 0) not in (4, 12):
        raise SystemExit("가로 정거장만 잇는다")
    rail_y = [e["position"]["y"] for e in ents if e["name"] in STRAIGHTS]
    part_rail_y = [e["position"]["y"] for e in part["entities"] if e["name"] in STRAIGHTS]
    dx = st["position"]["x"] + gap - first_wagon(part["entities"], None)
    dy = rail_y[0] - part_rail_y[0]
    taken = {(e["name"], e["position"]["x"], e["position"]["y"]): e["entity_number"] for e in ents}
    top = max(e["entity_number"] for e in ents)
    remap = {}
    for e in part["entities"]:
        q = dict(e, position={"x": e["position"]["x"] + dx, "y": e["position"]["y"] + dy})
        same = taken.get((q["name"], q["position"]["x"], q["position"]["y"]))
        if same is not None:
            remap[e["entity_number"]] = same
            continue
        top += 1
        remap[e["entity_number"]] = top
        q["entity_number"] = top
        ents.append(q)
    base["wires"] = (base.get("wires") or []) + [
        [remap[w[0]], w[1], remap[w[2]], w[3]] for w in part.get("wires") or [] if w[0] in remap and w[2] in remap
    ]


FLUID_PARTS = ("pump", "storage-tank", "pipe", "pipe-to-ground")
UNDER_STEP = {0: (0, -1), 4: (1, 0), 8: (0, 1), 12: (-1, 0)}


def partner(e, ents):
    d = (e.get("direction", 0) + 8) % 16
    sx, sy = UNDER_STEP[d]
    for k in range(1, 11):
        x, y = e["position"]["x"] + sx * k, e["position"]["y"] + sy * k
        for o in ents:
            if o["name"] == "pipe-to-ground" and o["position"]["x"] == x and o["position"]["y"] == y                     and o.get("direction", 0) == (d + 8) % 16 and o is not e:
                return o
    return None


def stop_side(bp):
    """복선의 다른 차선과 겹치는 정거장 반대쪽 유체 건물과, 짝이 그쪽에 있던 지하 파이프를 뺀다."""
    ents = bp["entities"]
    axis = [e["position"]["y"] for e in ents if e["name"] in STRAIGHTS][0]
    side = stop_of(ents)["position"]["y"] - axis
    drop = {id(e) for e in ents if e["name"] in FLUID_PARTS and (e["position"]["y"] - axis) * side < 0}
    for e in ents:
        if e["name"] == "pipe-to-ground" and id(e) not in drop:
            o = partner(e, ents)
            if o is not None and id(o) in drop:
                drop.add(id(e))
    keep = [e for e in ents if id(e) not in drop]
    remap = {}
    for i, e in enumerate(keep, 1):
        remap[e["entity_number"]] = i
        e["entity_number"] = i
    bp["entities"] = keep
    bp["wires"] = [[remap[w[0]], w[1], remap[w[2]], w[3]] for w in bp.get("wires") or [] if w[0] in remap and w[2] in remap]


COPPER = (5, 6)


def tanks_wired(bp):
    """회로 건물은 입력·출력을 거쳐 신호를 넘기므로 건물 단위로 잇고, 전선은 신호를 나르지 않아 뺀다."""
    ents = bp["entities"]
    root = {e["entity_number"]: e["entity_number"] for e in ents}

    def find(n):
        while root[n] != n:
            n = root[n]
        return n
    for w in bp.get("wires") or []:
        if w[1] not in COPPER and w[3] not in COPPER:
            root[find(w[0])] = find(w[2])
    stop = find(stop_of(ents)["entity_number"])
    tanks = [e for e in ents if e["name"] == "storage-tank"]
    return bool(tanks) and all(find(e["entity_number"]) == stop for e in tanks)


def belts(bp):
    """작성자가 입력·출력 벨트 안쪽에 둔 정수 조합기 신호가 그 벨트의 품목이다."""
    ents = bp.get("entities", []) or []
    if not ents:
        return []
    scale = 2 if bp.get("version", 0) < (2 << 48) else 1
    xs = [e["position"]["x"] for e in ents]
    ys = [e["position"]["y"] for e in ents]
    cx, cy = (min(xs) + max(xs)) / 2, (min(ys) + max(ys)) / 2
    step = {0: (0, -1), 4: (1, 0), 8: (0, 1), 12: (-1, 0)}
    at = {}
    for e in ents:
        if e["name"].endswith("transport-belt") or e["name"].endswith("underground-belt"):
            at[(math.floor(e["position"]["x"]), math.floor(e["position"]["y"]))] = e
    out = []
    for e in ents:
        if e["name"] != "constant-combinator":
            continue
        cb = e.get("control_behavior") or {}
        sig = [(f.get("index", 0), f["signal"]) for f in cb.get("filters") or []]
        for sec in (cb.get("sections") or {}).get("sections") or []:
            sig += [(f.get("index", 0), {"type": f.get("type", "item"), "name": f.get("name")}) for f in sec.get("filters") or []]
        items = [g["name"] for _, g in sorted(sig, key=lambda t: t[0]) if g.get("type", "item") == "item"]
        if not items:
            continue
        x, y = math.floor(e["position"]["x"]), math.floor(e["position"]["y"])
        near = [at[q] for q in ((x, y - 1), (x + 1, y), (x, y + 1), (x - 1, y)) if q in at]
        if not near:
            continue
        b = max(near, key=lambda n: (n["position"]["x"] - cx) ** 2 + (n["position"]["y"] - cy) ** 2)
        d = (b.get("direction", 0) * scale) % 16
        sx, sy = step[d]
        out.append({
            "name": b["name"], "n": b["entity_number"], "x": b["position"]["x"], "y": b["position"]["y"], "dir": d, "items": items,
            "out": sx * (b["position"]["x"] - cx) + sy * (b["position"]["y"] - cy) > 0,
        })
    return out


def info(bp):
    ents = bp.get("entities", []) or []
    xs = [e["position"]["x"] for e in ents]
    ys = [e["position"]["y"] for e in ents]
    counts = {}
    for e in ents:
        counts[e["name"]] = counts.get(e["name"], 0) + 1
    r = {
        "min": {"x": min(xs), "y": min(ys)},
        "max": {"x": max(xs), "y": max(ys)},
        "counts": counts,
        "stops": [
            {"name": e.get("station", ""), "x": e["position"]["x"], "y": e["position"]["y"], "dir": e.get("direction", 0)}
            for e in ents if e["name"] == "train-stop"
        ],
        "drills": [
            {"name": e["name"], "x": e["position"]["x"], "y": e["position"]["y"]}
            for e in ents if e["name"] in ("electric-mining-drill", "big-mining-drill", "burner-mining-drill")
        ],
        "ends": rail_ends(ents),
        "params": sorted(set(PARAM.findall(json.dumps(ents)))),
        "schedule": [
            r.get("station", "")
            for s in bp.get("schedules", []) or [] for r in (s.get("schedule", {}).get("records", []) or [])
        ],
    }
    recipes = {}
    for e in ents:
        if e.get("recipe"):
            recipes[e["recipe"]] = recipes.get(e["recipe"], 0) + 1
    if recipes:
        r["recipes"] = recipes
    marks = belts(bp)
    if marks:
        r["belts"] = marks
    if bp.get("snap-to-grid"):
        r["snap"] = {
            "w": bp["snap-to-grid"]["x"], "h": bp["snap-to-grid"]["y"],
            "absolute": bool(bp.get("absolute-snapping")),
            "rel": bp.get("position-relative-to-grid", {"x": 0, "y": 0}),
        }
    return r


LUA_WORDS = set("and break do else elseif end false for function goto if in local nil not or repeat return then true until while".split())


def lua(v, ind=""):
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, (int, float)):
        return repr(v)
    if isinstance(v, str):
        return '"' + "".join(c if c.isprintable() and c not in '"\\' else "".join("\\%03d" % b for b in c.encode("utf-8")) for c in v) + '"'
    if isinstance(v, list):
        if not v:
            return "{}"
        return "{\n" + "".join(ind + "  " + lua(x, ind + "  ") + ",\n" for x in v) + ind + "}"
    keys = sorted(v)
    return "{\n" + "".join(ind + "  " + ("%s = " % k if k.isidentifier() and k not in LUA_WORDS else "[%s] = " % json.dumps(k)) + lua(v[k], ind + "  ") + ",\n" for k in keys) + ind + "}"


def main():
    raw = sys.argv[1]
    manifest = json.load(open(os.path.join(HERE, "manifest.json"), encoding="utf-8"))
    os.makedirs(OUT, exist_ok=True)
    books = {}
    keys = []
    for m in manifest:
        page = books.get(m["page"])
        if page is None:
            page = json.load(open(os.path.join(raw, m["page"] + ".json"), encoding="utf-8"))
            page["_book"] = decode(page["blueprintString"])
            books[m["page"]] = page
        obj = find(page["_book"], m["book"], m["label"], m.get("nth"))
        if m["kind"] != "train":
            strip_trains(obj["blueprint"])
        if "attach" in m:
            obj = {"blueprint": json.loads(json.dumps(obj["blueprint"]))}
            attach(page["_book"], obj["blueprint"], m["attach"])
        wagon = None
        if m["kind"] in ("plate_unload", "plate_load", "fluid_load"):
            ents = obj["blueprint"]["entities"]
            wagon = first_wagon(ents, stop_of(ents)) - stop_of(ents)["position"]["x"]
        if m.get("side") == "stop":
            stop_side(obj["blueprint"])
        if "params" in m:
            obj = {"blueprint": fill({k: v for k, v in obj["blueprint"].items() if k != "parameters"}, m["params"],
                                     m.get("types"))}
        for e in obj["blueprint"].get("entities", []) or []:
            e["name"] = m.get("downgrade", {}).get(e["name"], e["name"])
        entry = {
            "key": m["key"], "kind": m["kind"], "label": m["label"], "variant": m.get("variant", ""),
            "source": {"title": page["title"], "url": "https://factorioprints.com/view/" + m["page"]},
            "info": info(obj["blueprint"]),
            "string": encode(obj),
        }
        if "rate" in m:
            entry["rate"] = m["rate"]
        if wagon is not None:
            entry["info"]["wagon"] = wagon
        if "attach" in m:
            entry["info"]["tanks_wired"] = tanks_wired(obj["blueprint"])
        with open(os.path.join(OUT, m["key"] + ".lua"), "w", encoding="utf-8", newline="\n") as f:
            f.write("return " + lua(entry) + "\n")
        keys.append(m["key"])
    with open(os.path.join(OUT, "index.lua"), "w", encoding="utf-8", newline="\n") as f:
        f.write("return {\n  entries = {\n" + "".join('    %s = require("blueprints.%s"),\n' % (k, k) for k in keys)
                + "  },\n  order = " + lua(keys, "  ") + ",\n}\n")
    print("bundled", len(keys))


main()
