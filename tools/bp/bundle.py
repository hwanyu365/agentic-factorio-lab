"""공개 청사진을 모드 데이터(mod/blueprints/*.lua)로 묶는다.

사용: python tools/bp/bundle.py <factorioprints 원본 JSON 폴더>
원본 JSON 은 factorioprints 의 청사진 페이지 데이터(blueprintString·title 포함)다.
"""
import base64
import json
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


def find(book, path_part, label):
    found = []
    walk(book, [], found)
    hits = [o for p, o in found if o["blueprint"].get("label") == label and any(path_part in x for x in p)]
    if len(hits) != 1:
        raise SystemExit("청사진 %r / %r 가 %d 개" % (path_part, label, len(hits)))
    return hits[0]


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
    }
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
        obj = find(page["_book"], m["book"], m["label"])
        entry = {
            "key": m["key"], "kind": m["kind"], "label": m["label"], "variant": m.get("variant", ""),
            "source": {"title": page["title"], "url": "https://factorioprints.com/view/" + m["page"]},
            "info": info(obj["blueprint"]),
            "string": encode(obj),
        }
        with open(os.path.join(OUT, m["key"] + ".lua"), "w", encoding="utf-8", newline="\n") as f:
            f.write("return " + lua(entry) + "\n")
        keys.append(m["key"])
    with open(os.path.join(OUT, "index.lua"), "w", encoding="utf-8", newline="\n") as f:
        f.write("return {\n  entries = {\n" + "".join('    %s = require("blueprints.%s"),\n' % (k, k) for k in keys)
                + "  },\n  order = " + lua(keys, "  ") + ",\n}\n")
    print("bundled", len(keys))


main()
