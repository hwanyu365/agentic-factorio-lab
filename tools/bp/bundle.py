"""공개 청사진을 모드 데이터(mod/blueprints/*.lua)로 묶는다.

사용: python tools/bp/bundle.py <factorioprints 원본 JSON 폴더>
원본 JSON 은 factorioprints 의 청사진 페이지 데이터(blueprintString·title 포함)다.
"""
import base64
import json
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


def fill(v, params):
    if isinstance(v, str):
        return PARAM.sub(lambda m: params.get(m.group(0), m.group(0)), v)
    if isinstance(v, list):
        return [fill(x, params) for x in v]
    if isinstance(v, dict):
        return {k: fill(x, params) for k, x in v.items()}
    return v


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
        if "params" in m:
            obj = {"blueprint": fill({k: v for k, v in obj["blueprint"].items() if k != "parameters"}, m["params"])}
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
        with open(os.path.join(OUT, m["key"] + ".lua"), "w", encoding="utf-8", newline="\n") as f:
            f.write("return " + lua(entry) + "\n")
        keys.append(m["key"])
    with open(os.path.join(OUT, "index.lua"), "w", encoding="utf-8", newline="\n") as f:
        f.write("return {\n  entries = {\n" + "".join('    %s = require("blueprints.%s"),\n' % (k, k) for k in keys)
                + "  },\n  order = " + lua(keys, "  ") + ",\n}\n")
    print("bundled", len(keys))


main()
