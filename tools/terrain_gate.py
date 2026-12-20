#!/usr/bin/env python3
"""Questmeister terrain gate (offline). Turns extracted WoW Forever terrain (root ADT files) into a
passability mask for Questmeister's routing: TerrainGate.lua.

This is not an elevation map. The addon gets no heights, only:
  * which terrain tiles were read (a crossing there is "known"; everywhere else it is "unknown"),
  * per 33.3 yd terrain chunk, which of its 8 x 8 quads (4.17 yd) are cliff faces: too steep to walk
    (grade over CLIMB_GRADE) and part of a steep patch whose height span is over STEP_YARDS.
A gentle slope, a small step (a steep patch spanning STEP_YARDS or less), a terrain hole (caves,
building floors) and a gap through a ridge are not cliff faces, so a crossing there stays allowed.

Inputs: root ADTs (map_A_B.adt, A from world y, B from world x), UiMapAssignment CSV (the game data export,
public) to check the road nodes, RoadData.lua. Our own code; it reads files only.
Usage: python3 tools/terrain_gate.py --adt DIR --uimap CSV --roads RoadData.lua --out TerrainGate.lua
"""
import argparse
import csv
import glob
import math
import os
import re
import struct
from collections import deque

TILE = 1600.0 / 3.0
CHUNK = TILE / 16.0
QUAD = CHUNK / 8.0
CLIMB_GRADE = math.tan(math.radians(50))   # steeper than this cannot be walked up
STEP_YARDS = 5.0                            # a steep patch spanning this much height or less is a step
MAP_INSTANCE = {"azeroth": 0, "kalimdor": 1}


def top_chunks(buf, start=0, end=None):
    end = len(buf) if end is None else end
    p = start
    while p + 8 <= end:
        tag = buf[p:p + 4][::-1].decode("ascii", "replace")
        size = struct.unpack_from("<I", buf, p + 4)[0]
        yield tag, p + 8, size
        p += 8 + size


def read_tile(path):
    """Per chunk (ix, iy): (base x, base y, 9x9 outer, 8x8 inner heights, 8x8 holes)."""
    buf = open(path, "rb").read()
    out = {}
    for tag, off, size in top_chunks(buf):
        if tag != "MCNK":
            continue
        flags, ix, iy = struct.unpack_from("<III", buf, off)
        px, py, pz = struct.unpack_from("<3f", buf, off + 0x68)
        if flags & 0x10000:
            rows = struct.unpack_from("<8B", buf, off + 0x14)
            holes = [[(rows[r] >> c) & 1 for c in range(8)] for r in range(8)]
        else:
            low = struct.unpack_from("<H", buf, off + 0x3C)[0]
            holes = [[(low >> ((r // 2) * 4 + (c // 2))) & 1 for c in range(8)] for r in range(8)]
        mcvt = None
        for t2, o2, _s2 in top_chunks(buf, off + 128, off + size):
            if t2 == "MCVT":
                mcvt = struct.unpack_from("<145f", buf, o2)
        if mcvt is None:
            continue
        outer, inner, p = [], [], 0
        for r in range(17):
            if r % 2 == 0:
                outer.append([pz + v for v in mcvt[p:p + 9]])
                p += 9
            else:
                inner.append([pz + v for v in mcvt[p:p + 8]])
                p += 8
        out[(ix, iy)] = (px, py, outer, inner, holes)
    return out


def quad_info(outer, inner, r, c):
    """Steepest grade inside quad (r, c) and its low and high heights."""
    o = (outer[r][c], outer[r][c + 1], outer[r + 1][c], outer[r + 1][c + 1])
    m = inner[r][c]
    half = QUAD * math.sqrt(0.5)
    g = max(abs(v - m) / half for v in o)
    g = max(g, abs(o[0] - o[1]) / QUAD, abs(o[2] - o[3]) / QUAD, abs(o[0] - o[2]) / QUAD, abs(o[1] - o[3]) / QUAD)
    return g, min(o + (m,)), max(o + (m,))


def build(adt_dir):
    tiles = {}
    for path in sorted(glob.glob(os.path.join(adt_dir, "*_*_*.adt"))):
        name = os.path.basename(path)
        mt = re.match(r"^([a-z]+)_(\d+)_(\d+)\.adt$", name)
        if not mt or mt.group(1) not in MAP_INSTANCE:
            continue
        tiles[(MAP_INSTANCE[mt.group(1)], int(mt.group(2)), int(mt.group(3)))] = read_tile(path)
    # global quad grid per instance: column u = A*128 + ix*8 + c (world y falling), row v = B*128 + iy*8 + r
    steep, span_lo, span_hi = {}, {}, {}
    for (inst, a, b), chunks in tiles.items():
        for (ix, iy), (px, py, outer, inner, holes) in chunks.items():
            ex, ey = (32 - b) * TILE - iy * CHUNK, (32 - a) * TILE - ix * CHUNK
            if abs(px - ex) > 0.5 or abs(py - ey) > 0.5:
                raise SystemExit("chunk position does not match the axis convention in %s_%d_%d" % (inst, a, b))
            for r in range(8):
                for c in range(8):
                    if holes[r][c]:
                        continue
                    g, lo, hi = quad_info(outer, inner, r, c)
                    if g > CLIMB_GRADE:
                        key = (inst, a * 128 + ix * 8 + c, b * 128 + iy * 8 + r)
                        steep[key] = g
                        span_lo[key], span_hi[key] = lo, hi
    # steep patches (8-connected); a patch is a cliff face when its height span is over STEP_YARDS
    cliff, seen, patches = set(), set(), []
    for key in steep:
        if key in seen:
            continue
        seen.add(key)
        q, members = deque([key]), []
        while q:
            k = q.popleft()
            members.append(k)
            inst, u, v = k
            for du in (-1, 0, 1):
                for dv in (-1, 0, 1):
                    n = (inst, u + du, v + dv)
                    if n in steep and n not in seen:
                        seen.add(n)
                        q.append(n)
        lo = min(span_lo[k] for k in members)
        hi = max(span_hi[k] for k in members)
        patches.append((len(members), hi - lo))
        if hi - lo > STEP_YARDS:
            cliff.update(members)
    return tiles, steep, cliff, patches


def quad_of(wx, wy):
    """Global quad (u, v) for world x (north), world y (west)."""
    return int(math.floor((32 * TILE - wy) / QUAD)), int(math.floor((32 * TILE - wx) / QUAD))


def crossing(cliff, covered, inst, ax, ay, bx, by, step=2.0, slack=6.0):
    """'ok', 'cliff' or 'unknown' for a straight walk from (ax, ay) to (bx, by), same rule as Terrain.lua:
    an end on a cliff face is unknown (a mine, cave, building or bridge), the first and last `slack` yards
    are not checked, then one check every `step` yards."""
    if (inst,) + quad_of(ax, ay) in cliff or (inst,) + quad_of(bx, by) in cliff:
        return "unknown"
    d = math.hypot(bx - ax, by - ay)
    if d <= 2 * slack:
        u, v = quad_of((ax + bx) / 2, (ay + by) / 2)
        return "ok" if (inst, u // 128, v // 128) in covered else "unknown"
    n = max(1, int(math.ceil((d - 2 * slack) / step)))
    known = True
    for i in range(n + 1):
        t = (slack + (d - 2 * slack) * i / n) / d
        u, v = quad_of(ax + (bx - ax) * t, ay + (by - ay) * t)
        if (inst, u // 128, v // 128) not in covered:
            known = False
            continue
        if (inst, u, v) in cliff:
            return "cliff"
    return "ok" if known else "unknown"


def every(pattern, text):
    """All matches of pattern in text, as group tuples."""
    rx, pos, out = re.compile(pattern), 0, []
    while True:
        m = rx.search(text, pos)
        if not m:
            return out
        out.append(m.groups())
        pos = m.end()


def load_uimap(path):
    regions = {}
    with open(path, encoding="utf-8") as fh:
        rows = csv.reader(fh)
        head = next(rows)
        col = {h: i for i, h in enumerate(head)}
        for r in rows:
            if r[col["UiMin_0"]] == "0" and r[col["UiMin_1"]] == "0" and r[col["UiMax_0"]] == "1" and r[col["UiMax_1"]] == "1":
                m = int(r[col["UiMapID"]])
                if m not in regions:
                    regions[m] = (int(r[col["MapID"]]), float(r[col["Region_0"]]), float(r[col["Region_1"]]),
                                  float(r[col["Region_3"]]), float(r[col["Region_4"]]))
    return regions


def to_world(regions, m, x, y):
    inst, x0, y0, x1, y1 = regions[m]
    return inst, x1 - y / 100.0 * (x1 - x0), y1 - x / 100.0 * (y1 - y0)


def emit(path, tiles, cliff, build_str, checks):
    covered = sorted(set(k for k in tiles))
    by_chunk = {}
    for inst, u, v in cliff:
        ck = (inst, u // 8, v // 8)
        by_chunk.setdefault(ck, [0] * 8)
        by_chunk[ck][v % 8] |= 1 << (u % 8)
    lines = [
        "-- Questmeister TerrainGate.lua: where the terrain has a cliff a walk cannot cross. Generated by",
        "-- tools/terrain_gate.py from the client's own terrain files (build %s). Our own data, no heights:" % build_str,
        "-- tiles[instance] lists the terrain tiles read (\"A B\": A from world y, B from world x, 533.3 yd each);",
        "-- cliff[instance][chunk] is 16 hex digits, two per quad row (8 rows of 4.17 yd, row 1 is the north",
        "-- edge), bit c set (c = 0 is the west column) = a cliff face. chunk = cu * 1024 + cv, where",
        "-- cu = floor((32 * 533.33 - world y) / 33.33) and cv = floor((32 * 533.33 - world x) / 33.33).",
        "-- Outside the tiles the terrain is unknown and routes behave as before.",
        "local _, QM = ...",
        "",
        "QM.TERRAIN_GATE = {",
        "    version = 1,",
        "    terrainBuild = \"%s\"," % build_str,
        "    climbGrade = %.3f, stepYards = %.1f," % (CLIMB_GRADE, STEP_YARDS),
    ]
    lines.append("    -- Known spots (uiMap, x, y in 0-100, world x, world y): the addon compares the game's own map to")
    lines.append("    -- world conversion with these and leaves the gate off when they disagree by over 25 yd.")
    lines.append("    check = {")
    for m, x, y, wx, wy, lab in checks:
        lines.append("        { %d, %.1f, %.1f, %.1f, %.1f }, -- %s" % (m, x, y, wx, wy, lab))
    lines.append("    },")
    lines.append("    tiles = {")
    insts = sorted(set(k[0] for k in covered))
    for inst in insts:
        names = ", ".join('"%d %d"' % (a, b) for i2, a, b in covered if i2 == inst)
        lines.append("        [%d] = { %s }," % (inst, names))
    lines.append("    },")
    lines.append("    cliff = {")
    for inst in insts:
        lines.append("        [%d] = {" % inst)
        keys = sorted(k for k in by_chunk if k[0] == inst)
        row = []
        for k in keys:
            row.append('[%d]="%s"' % (k[1] * 1024 + k[2], "".join("%02x" % b for b in by_chunk[k])))
            if len(row) == 5:
                lines.append("            " + ", ".join(row) + ",")
                row = []
        if row:
            lines.append("            " + ", ".join(row) + ",")
        lines.append("        },")
    lines.append("    },")
    lines.append("}")
    with open(path, "w", encoding="utf-8", newline="\n") as fh:
        fh.write("\n".join(lines) + "\n")
    return len(by_chunk)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--adt", required=True)
    ap.add_argument("--uimap", required=True)
    ap.add_argument("--roads", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--build", default="1.60.1.71139")
    ap.add_argument("--report")
    args = ap.parse_args()
    tiles, steep, cliff, patches = build(args.adt)
    covered = set(tiles)
    regions = load_uimap(args.uimap)
    src = open(args.roads, encoding="utf-8").read()
    nodes = {k: (int(m), float(x), float(y), lab) for k, m, x, y, lab in
             every(r'(\w+) = \{ (\d+), ([\d.]+), ([\d.]+), "([^"]*)" \}', src)}
    checks = []
    for k in ("el_ns", "el_gold", "sw_gate"):
        if k in nodes:
            m, x, y, lab = nodes[k]
            _inst, wx, wy = to_world(regions, m, x, y)
            checks.append((m, x, y, wx, wy, lab))
    nchunks = emit(args.out, tiles, cliff, args.build, checks)
    edges = every(r'"(\w+) (\w+)"', src.split("edges = {", 1)[1])
    out = []
    out.append("tiles=%d steep quads=%d steep patches=%d cliff quads=%d chunks with cliffs=%d" %
               (len(covered), len(steep), len(patches), len(cliff), nchunks))
    inside = 0
    for k, (m, x, y, lab) in sorted(nodes.items()):
        if m not in regions:
            continue
        inst, wx, wy = to_world(regions, m, x, y)
        u, v = quad_of(wx, wy)
        if (inst, u // 128, v // 128) in covered:
            inside += 1
            out.append("node %-12s %-30s map %d %.1f,%.1f world %.1f,%.1f%s" %
                       (k, lab, m, x, y, wx, wy, "  ON A CLIFF QUAD" if (inst, u, v) in cliff else ""))
    out.append("road nodes on read terrain: %d of %d" % (inside, len(nodes)))
    counts = {}
    for a, b in edges:
        if a not in nodes or b not in nodes:
            continue
        ia, ax, ay = to_world(regions, *nodes[a][:3])
        ib, bx, by = to_world(regions, *nodes[b][:3])
        verdict = crossing(cliff, covered, ia, ax, ay, bx, by) if ia == ib else "unknown"
        counts[verdict] = counts.get(verdict, 0) + 1
        if verdict != "unknown":
            out.append("edge %-26s %s" % (a + " " + b, verdict))
    out.append("edges: " + ", ".join("%s=%d" % kv for kv in sorted(counts.items())))
    text = "\n".join(out) + "\n"
    if args.report:
        open(args.report, "w", encoding="utf-8").write(text)
    print(text)


if __name__ == "__main__":
    main()
