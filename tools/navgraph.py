#!/usr/bin/env python3
"""Turn Questmeister road recordings into RoadData.lua nodes and edges.

Questmeister's own road data, never Shortest Path Forever's. In game:
  /questmeister navrec on      record where you start and stop moving and change zone
  /questmeister navmark label  mark a bend, crossing or doorway
  /questmeister navrec off     then /reload so the points are written to disk
Then:
  python3 tools/navgraph.py <WTF/Account/NAME/SavedVariables/Questmeister.lua> [merge_pct]
prints Lua lines to paste into QM.NAV_ROADS (Questmeister/RoadData.lua). Points on the same
map closer than merge_pct (map percent, default 1.0) become one node; points recorded one
after another in a session become an edge (walked, so walkable).
"""
import re
import sys


def load(path):
    text = open(path, encoding="utf-8", errors="replace").read()
    head, sep, rest = text.partition("[\"navRecord\"]")
    if not sep:
        sys.exit("no navRecord in " + path)
    blocks, pts = [], []
    re.sub(r"\{([^{}]*)\}", lambda mt: blocks.append(mt.group(1)) or "", rest)
    for body in blocks:
        vals = {}
        re.sub(r"\[\"(\w)\"\]\s*=\s*\"?([^\",\n]*)\"?", lambda mt: vals.__setitem__(mt.group(1), mt.group(2)) or "", body)
        if "m" in vals and "x" in vals and "y" in vals:
            pts.append({
                "m": int(float(vals["m"])), "x": float(vals["x"]), "y": float(vals["y"]),
                "s": int(float(vals.get("s", 0) or 0)), "l": vals.get("l"), "k": vals.get("k"),
            })
    return pts


def build(pts, merge):
    nodes = []  # [map, x, y, count, label]
    for p in pts:
        best = None
        for i, n in enumerate(nodes):
            if n[0] == p["m"] and abs(n[1] - p["x"]) <= merge and abs(n[2] - p["y"]) <= merge:
                best = i
                break
        if best is None:
            nodes.append([p["m"], p["x"], p["y"], 1, p["l"]])
            best = len(nodes) - 1
        else:
            n = nodes[best]
            n[1] = (n[1] * n[3] + p["x"]) / (n[3] + 1)
            n[2] = (n[2] * n[3] + p["y"]) / (n[3] + 1)
            n[3] += 1
            n[4] = n[4] or p["l"]
        p["node"] = best
    edges = set()
    for a, b in zip(pts, pts[1:]):
        if a["s"] == b["s"] and a["node"] != b["node"]:
            edges.add(tuple(sorted((a["node"], b["node"]))))
    return nodes, sorted(edges)


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    merge = float(sys.argv[2]) if len(sys.argv) > 2 else 1.0
    pts = load(sys.argv[1])
    nodes, edges = build(pts, merge)
    print("-- %d recorded points -> %d nodes, %d edges (merge %.2f%%)" % (len(pts), len(nodes), len(edges), merge))
    for i, n in enumerate(nodes):
        label = (n[4] or "Recorded road").replace('"', "'")
        print('        rec_%d = { %d, %.1f, %.1f, "%s" },' % (i, n[0], n[1], n[2], label))
    print("    -- edges:")
    print("        " + ", ".join('"rec_%d rec_%d"' % e for e in edges) + ",")


if __name__ == "__main__":
    main()
