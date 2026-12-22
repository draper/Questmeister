#!/usr/bin/env python3
"""Questmeister road graph from the client's own road terrain textures (offline).

RoadData.lua carries a generated block: road nodes and edges for zones that have a dedicated road
texture (darkshoreroad, barrensroad01, ...). The block sits between the markers
"road textures: begin" and "road textures: end" and is rewritten whole by this tool. Hand-built and
walked zones outside the block are never touched.

How it works
  fetch   downloads, for one client build, the game tables (UiMap, UiMapAssignment, AreaTable), each
          continent's map file, and per terrain tile the root ADT (zone of every 33 yd chunk) and the
          texture ADT (texture layers and alpha maps). Files come from the public wago.tools CASC
          service by file id; texture names come from the public community listfile.
  emit    for every zone map, lays the texture weights of the road textures on a 2 yd grid, keeps the
          chunks that belong to the zone, thins the road mask to a one pixel line, turns the line
          into nodes and edges (bends within 10 yd are dropped, no edge is longer than 250 yd),
          joins road ends that stop within 150 yd of another road, and writes the block.

Usage
  python3 tools/road_textures.py fetch --work DIR [--build 1.60.1.71542]
  python3 tools/road_textures.py emit  --work DIR --roads Questmeister/RoadData.lua [--build ...]
Needs numpy and scipy for emit. Zones with no dedicated road texture get no generated roads.
"""
import argparse, collections, csv, math, os, re, struct, sys, time, urllib.request
import concurrent.futures as cf

TILE = 1600.0 / 3.0
CHUNK = TILE / 16.0
PIXEL = TILE / 1024.0
UA = {"User-Agent": "curl/8.5.0"}
WDT = {0: 775971, 1: 782779}          # Eastern Kingdoms, Kalimdor (file ids of the map files)
MAPNAME = {0: "azeroth", 1: "kalimdor"}
CITIES = {1453, 1454, 1455, 1456, 1457, 1458}
ROAD_NAME = re.compile(r"road|cobble|brick|pave", re.I)
ROAD_SKIP = re.compile(r"expansion0[1-9]|titan|dragonblight|orgrim|ironforge|ashzara|zulgurub|burningstepps|dirtroadgrass", re.I)
THRESHOLD = 0.15      # texture weight that counts as road
CLOSE = 2             # pixels of gap closed in the road mask
MIN_COMPONENT_YD = 300.0
JOIN_YD = 150.0
BEGIN = "-- road textures: begin"
END = "-- road textures: end"
DB2 = ["UiMap", "UiMapAssignment", "AreaTable"]


def get(url, tries=4):
    err = None
    for i in range(tries):
        try:
            return urllib.request.urlopen(urllib.request.Request(url, headers=UA), timeout=120).read()
        except Exception as ex:
            err = ex
            time.sleep(2 * (i + 1))
    raise SystemExit("download failed: %s (%s)" % (url, err))


def casc(fdid, build):
    return get("https://wago.tools/api/casc/%d?download&version=%s" % (fdid, build))


def box_chunks(buf, start=0, end=None):
    end = len(buf) if end is None else end
    p = start
    while p + 8 <= end:
        tag = buf[p:p + 4][::-1].decode("latin1")
        size = struct.unpack_from("<I", buf, p + 4)[0]
        yield tag, p + 8, size
        p += 8 + size


def map_file_ids(wdt):
    """per tile (a, b): root and texture file ids, from the MAID chunk. File a_b: a follows world y, b world x."""
    for tag, o, sz in box_chunks(wdt):
        if tag == "MAID":
            out = {}
            for a in range(64):
                for b in range(64):
                    e = struct.unpack_from("<8I", wdt, o + (b * 64 + a) * 32)
                    if e[0]:
                        out[(a, b)] = (e[0], e[3])
            return out
    raise SystemExit("no MAID chunk")


def read_csv(path):
    return list(csv.DictReader(open(path, encoding="utf-8", errors="replace")))


def zone_maps(work, build):
    um = {r["ID"]: r for r in read_csv(os.path.join(work, "UiMap.%s.csv" % build))}
    zones = {}
    for r in read_csv(os.path.join(work, "UiMapAssignment.%s.csv" % build)):
        u = um.get(r["UiMapID"], {})
        uid = int(r["UiMapID"])
        if u.get("Type") == "3" and r["MapID"] in ("0", "1") and uid not in (2482, 2548, 2652):
            reg = [float(r["Region_%d" % i]) for i in range(6)]
            zones[uid] = dict(name=u["Name_lang"], map=int(r["MapID"]), area=int(r["AreaID"]),
                              xmin=reg[0], ymin=reg[1], xmax=reg[3], ymax=reg[4])
    return zones


def zone_tiles(z):
    a0 = math.floor(32 - z["ymax"] / TILE); a1 = math.floor(32 - z["ymin"] / TILE)
    b0 = math.floor(32 - z["xmax"] / TILE); b1 = math.floor(32 - z["xmin"] / TILE)
    return [(a, b) for a in range(a0, a1 + 1) for b in range(b0, b1 + 1)]


def cmd_fetch(args):
    work = args.work
    os.makedirs(work, exist_ok=True)
    for t in DB2:
        out = os.path.join(work, "%s.%s.csv" % (t, args.build))
        if not os.path.exists(out):
            open(out, "wb").write(get("https://wago.tools/db2/%s/csv?build=%s" % (t, args.build)))
    lf = os.path.join(work, "listfile.csv")
    if not os.path.exists(lf):
        open(lf, "wb").write(get("https://github.com/wowdev/wow-listfile/releases/latest/download/community-listfile.csv"))
    zones = zone_maps(work, args.build)
    jobs = []
    for d in ("root", "tex0"):
        os.makedirs(os.path.join(work, d), exist_ok=True)
    for m in (0, 1):
        wdt = os.path.join(work, "%s.wdt" % MAPNAME[m])
        if not os.path.exists(wdt):
            open(wdt, "wb").write(casc(WDT[m], args.build))
        ids = map_file_ids(open(wdt, "rb").read())
        need = set()
        for z in zones.values():
            if z["map"] == m:
                need |= set(zone_tiles(z))
        for k in sorted(need & set(ids)):
            root, tex = ids[k]
            jobs.append((os.path.join(work, "root", "%s_%d_%d.adt" % (MAPNAME[m], k[0], k[1])), root))
            jobs.append((os.path.join(work, "tex0", "%s_%d_%d_tex0.adt" % (MAPNAME[m], k[0], k[1])), tex))

    def one(job):
        path, fdid = job
        if os.path.exists(path) and os.path.getsize(path) > 0:
            return 0
        data = casc(fdid, args.build)
        open(path, "wb").write(data)
        return len(data)
    done = 0
    with cf.ThreadPoolExecutor(4) as ex:
        for i, n in enumerate(ex.map(one, jobs)):
            done += n
            if i % 200 == 0:
                print(i, "of", len(jobs), "files", flush=True)
    print("fetched", len(jobs), "files,", done // 1000000, "MB new")


# ----------------------------------------------------------------------------- texture files
def alpha_layer(mcal, off, flags, nxt, np):
    if not flags & 0x100:
        return None
    if flags & 0x200:
        out = bytearray()
        p = off
        while len(out) < 4096 and p < len(mcal):
            c = mcal[p]
            p += 1
            n = c & 0x7f
            if c & 0x80:
                out += bytes([mcal[p]]) * n
                p += 1
            else:
                out += mcal[p:p + n]
                p += n
        return np.frombuffer(bytes(out[:4096]).ljust(4096, b"\0"), np.uint8).reshape(64, 64).astype(np.float32) / 255
    if nxt - off >= 4096:
        return np.frombuffer(mcal[off:off + 4096], np.uint8).reshape(64, 64).astype(np.float32) / 255
    raw = np.frombuffer(mcal[off:off + 2048], np.uint8)
    return np.stack([raw & 15, raw >> 4], 1).reshape(-1)[:4096].reshape(64, 64).astype(np.float32) / 15


def parse_tex(buf, np):
    """(texture file ids, 256 chunks of [(texture index, weight 64x64)]). A layer's weight is its alpha
    times what the layers above leave; the base layer gets the rest."""
    tex = []
    out = []
    for tag, o, sz in box_chunks(buf):
        if tag == "MDID":
            tex = list(struct.unpack_from("<%dI" % (sz // 4), buf, o))
        elif tag == "MCNK":
            layers = []
            mcal = b""
            for t2, o2, s2 in box_chunks(buf, o, o + sz):
                if t2 == "MCLY":
                    layers = [struct.unpack_from("<4I", buf, o2 + 16 * k) for k in range(s2 // 16)]
                elif t2 == "MCAL":
                    mcal = buf[o2:o2 + s2]
            w = [None] * len(layers)
            rem = np.ones((64, 64), np.float32)
            for k in range(len(layers) - 1, 0, -1):
                nxt = layers[k + 1][2] if k + 1 < len(layers) else len(mcal)
                a = alpha_layer(mcal, layers[k][2], layers[k][1], nxt, np)
                if a is None:
                    a = np.zeros((64, 64), np.float32)
                w[k] = a * rem
                rem = rem * (1 - a)
            if layers:
                w[0] = rem
            out.append([(layers[k][0], w[k]) for k in range(len(layers))])
    return tex, out


def chunk_areas(buf):
    return [struct.unpack_from("<I", buf, o + 52)[0] for tag, o, sz in box_chunks(buf) if tag == "MCNK"]


# ----------------------------------------------------------------------------- image work
def thin(img, np):
    """Zhang-Suen thinning of a boolean image."""
    img = np.pad(img.astype(np.uint8), 1)
    while True:
        changed = 0
        for step in (0, 1):
            P = img
            p2 = P[:-2, 1:-1]; p3 = P[:-2, 2:]; p4 = P[1:-1, 2:]; p5 = P[2:, 2:]
            p6 = P[2:, 1:-1]; p7 = P[2:, :-2]; p8 = P[1:-1, :-2]; p9 = P[:-2, :-2]
            c = P[1:-1, 1:-1]
            B = p2.astype(np.int16) + p3 + p4 + p5 + p6 + p7 + p8 + p9
            seq = [p2, p3, p4, p5, p6, p7, p8, p9, p2]
            A = sum(((seq[i] == 0) & (seq[i + 1] == 1)).astype(np.int16) for i in range(8))
            if step == 0:
                cond = (p2 * p4 * p6 == 0) & (p4 * p6 * p8 == 0)
            else:
                cond = (p2 * p4 * p8 == 0) & (p2 * p6 * p8 == 0)
            rm = (c == 1) & (B >= 2) & (B <= 6) & (A == 1) & cond
            n = int(rm.sum())
            if n:
                img[1:-1, 1:-1][rm] = 0
                changed += n
        if not changed:
            break
    return img[1:-1, 1:-1].astype(bool)


def rdp(pts, eps, np):
    if len(pts) < 3:
        return pts
    a = np.array(pts[0], float)
    b = np.array(pts[-1], float)
    ab = b - a
    L = math.hypot(*ab)
    P = np.array(pts[1:-1], float)
    d = np.hypot(*(P - a).T) if L == 0 else np.abs(ab[0] * (P[:, 1] - a[1]) - ab[1] * (P[:, 0] - a[0])) / L
    i = int(d.argmax())
    if d[i] > eps:
        left = rdp(pts[:i + 2], eps, np)
        right = rdp(pts[i + 1:], eps, np)
        return left[:-1] + right
    return [pts[0], pts[-1]]


NB = [(-1, -1), (-1, 0), (-1, 1), (0, -1), (0, 1), (1, -1), (1, 0), (1, 1)]


def line_graph(sk, res, np, eps_yd=10.0, maxseg_yd=250.0, spur_yd=60.0, minlen_yd=MIN_COMPONENT_YD):
    """one pixel lines -> (nodes [(row, col)], edges [(i, j)])"""
    S = set(map(tuple, np.argwhere(sk).tolist()))

    def nbrs(p):
        r, c = p
        return [(r + dr, c + dc) for dr, dc in NB if (r + dr, c + dc) in S]
    while True:                                   # cut short spurs
        deg = {p: len(nbrs(p)) for p in S}
        cut = []
        for e in sorted(p for p, d in deg.items() if d == 1):
            path = [e]
            prev = None
            cur = e
            hit = False
            while len(path) * res <= spur_yd:
                nb = [q for q in nbrs(cur) if q != prev and q not in path]
                if not nb:
                    break
                if len(nb) > 1 or deg[nb[0]] >= 3:
                    hit = True
                    break
                prev = cur
                cur = nb[0]
                path.append(cur)
                if deg[cur] >= 3:
                    hit = True
                    path.pop()
                    break
            if hit and len(path) * res <= spur_yd:
                cut.append(path)
        if not cut:
            break
        for path in cut:
            for q in path:
                S.discard(q)
    deg = {p: len(nbrs(p)) for p in S}
    N = {p for p, d in deg.items() if d != 2}
    cid = {}
    clusters = []
    for p in sorted(N):
        if p in cid:
            continue
        stack = [p]
        cid[p] = len(clusters)
        members = [p]
        while stack:
            u = stack.pop()
            for q in nbrs(u):
                if q in N and q not in cid:
                    cid[q] = len(clusters)
                    stack.append(q)
                    members.append(q)
        clusters.append(members)
    pos = [tuple(np.mean(m, axis=0)) for m in clusters]
    chains = []
    used = set()
    for p in sorted(N):
        for q in nbrs(p):
            if q in N or (p, q) in used:
                continue
            path = [p, q]
            prev = p
            cur = q
            while cur not in N:
                nb = [x for x in nbrs(cur) if x != prev]
                if not nb:
                    break
                prev = cur
                cur = nb[0]
                path.append(cur)
            if cur in N:
                used.add((p, q))
                used.add((cur, path[-2]))
                if cid[p] != cid[cur] or len(path) > 6:
                    chains.append((cid[p], cid[cur], path))
    covered = set(x for _, _, pth in chains for x in pth) | N
    for p in sorted(S):
        if p in covered:
            continue
        path = [p]
        prev = None
        cur = p
        covered.add(p)
        while True:
            nb = [x for x in nbrs(cur) if x != prev and x not in covered]
            if not nb:
                break
            prev = cur
            cur = nb[0]
            covered.add(cur)
            path.append(cur)
        if len(path) * res >= minlen_yd:
            pos.append(path[0])
            chains.append((len(pos) - 1, len(pos) - 1, path + [path[0]]))
    nodes = [tuple(x) for x in pos]
    edges = set()

    def add(pt):
        nodes.append(tuple(pt))
        return len(nodes) - 1
    for a, b, path in chains:
        pts = [nodes[a]] + [tuple(x) for x in path[1:-1]] + [nodes[b]]
        ids = [a] + [add(pt) for pt in rdp(pts, eps_yd / res, np)[1:-1]] + [b]
        for i, j in zip(ids, ids[1:]):
            k = int(math.hypot(nodes[j][0] - nodes[i][0], nodes[j][1] - nodes[i][1]) * res // maxseg_yd)
            prev = i
            for s in range(1, k + 1):
                t = s / (k + 1)
                cur = add((nodes[i][0] + (nodes[j][0] - nodes[i][0]) * t, nodes[i][1] + (nodes[j][1] - nodes[i][1]) * t))
                edges.add((min(prev, cur), max(prev, cur)))
                prev = cur
            edges.add((min(prev, j), max(prev, j)))
    edges = {e for e in edges if e[0] != e[1]}
    adj = collections.defaultdict(list)
    for a, b in edges:
        adj[a].append(b)
        adj[b].append(a)
    comp = {}
    members = []
    for n in sorted(adj):
        if n in comp:
            continue
        st = [n]
        comp[n] = len(members)
        mem = [n]
        while st:
            u = st.pop()
            for v in adj[u]:
                if v not in comp:
                    comp[v] = len(members)
                    st.append(v)
                    mem.append(v)
        members.append(mem)
    length = collections.Counter()
    for a, b in edges:
        length[comp[a]] += math.hypot(nodes[a][0] - nodes[b][0], nodes[a][1] - nodes[b][1]) * res
    keep = {n for c, mem in enumerate(members) if length[c] >= minlen_yd for n in mem}
    fe = sorted(e for e in edges if e[0] in keep and e[1] in keep)
    used_n = sorted({x for e in fe for x in e})
    remap = {n: i for i, n in enumerate(used_n)}
    return [nodes[n] for n in used_n], [(remap[a], remap[b]) for a, b in fe]


# ----------------------------------------------------------------------------- the zone loop
def strip_block(text):
    return re.sub(r"\n        " + re.escape(BEGIN) + r".*?\n        " + re.escape(END), "", text, flags=re.S)


def parse_roads(text):
    """nodes {key: (map, x, y, label)} and edge pairs of the hand-built part (outside the generated block)."""
    cut = strip_block(text)
    nodes = {}
    for m in re.finditer(r'^\s+(\w+) = \{ (\d+), ([\d.]+), ([\d.]+), "([^"]*)" \}', cut, re.M):
        nodes[m.group(1)] = (int(m.group(2)), float(m.group(3)), float(m.group(4)), m.group(5))
    start = cut.find("edges = {")
    end = cut.find("\n    },\n}", start)
    edges = [(a, b) for a, b in re.findall(r'"(\w+) (\w+)"', cut[start:end]) if a in nodes and b in nodes]
    return nodes, edges


def insert_before(text, anchor, block):
    i = text.find(anchor)
    if i < 0:
        raise SystemExit("anchor not found: " + anchor.strip()[:40])
    return text[:i] + block + text[i:]


def cmd_emit(args):
    import numpy as np
    from scipy import ndimage
    from scipy.spatial import cKDTree
    work, build = args.work, args.build
    zones = zone_maps(work, build)
    area = {int(r["ID"]): r for r in read_csv(os.path.join(work, "AreaTable.%s.csv" % build))}
    zone_of_area_id = {z["area"]: uid for uid, z in zones.items() if z["area"] > 0}

    def zone_of(a):
        for _ in range(8):
            if a in zone_of_area_id:
                return zone_of_area_id[a]
            a = int(area[a]["ParentAreaID"]) if a in area else 0
            if not a:
                break
        return 0
    texfiles = {}
    for f in os.listdir(os.path.join(work, "tex0")):
        m = re.match(r"(\w+)_(\d+)_(\d+)_tex0\.adt$", f)
        if m:
            texfiles[(0 if m.group(1) == "azeroth" else 1, int(m.group(2)), int(m.group(3)))] = os.path.join(work, "tex0", f)
    want = set()
    for f in texfiles.values():
        buf = open(f, "rb").read()
        for tag, o, sz in box_chunks(buf):
            if tag == "MDID":
                want |= set(struct.unpack_from("<%dI" % (sz // 4), buf, o))
    wants = set(map(str, want))
    names = {}
    for line in open(os.path.join(work, "listfile.csv"), encoding="utf-8", errors="replace"):
        i = line.find(";")
        if line[:i] in wants:
            names[int(line[:i])] = line[i + 1:].strip()
    road = {f for f, n in names.items() if ROAD_NAME.search(n) and not ROAD_SKIP.search(n)}
    print("road textures:", len(road))
    text = open(args.roads, encoding="utf-8").read()
    hand_nodes, hand_edges = parse_roads(text)
    have = set(v[0] for v in hand_nodes.values())
    cache = {}

    def tile_data(m, a, b):
        k = (m, a, b)
        if k not in cache:
            f = texfiles.get(k)
            if not f:
                cache[k] = None
            else:
                tex, ch = parse_tex(open(f, "rb").read(), np)
                rp = os.path.join(work, "root", "%s_%d_%d.adt" % (MAPNAME[m], a, b))
                cache[k] = (tex, ch, chunk_areas(open(rp, "rb").read()) if os.path.exists(rp) else None)
            if len(cache) > 40:
                cache.pop(next(iter(cache)))
        return cache[k]

    def to_pct(z, wx, wy):
        return (z["ymax"] - wy) / (z["ymax"] - z["ymin"]) * 100, (z["xmax"] - wx) / (z["xmax"] - z["xmin"]) * 100

    def to_world(z, x, y):
        return z["xmax"] - y / 100 * (z["xmax"] - z["xmin"]), z["ymax"] - x / 100 * (z["ymax"] - z["ymin"])
    out_nodes = {}
    out_edges = []
    out_zones = {}
    stats = []
    for zid in sorted(zones):
        z = zones[zid]
        if zid in CITIES or zid in have:
            continue
        ts = zone_tiles(z)
        a0 = min(a for a, b in ts); b0 = min(b for a, b in ts); b1 = max(b for a, b in ts); a1 = max(a for a, b in ts)
        ds = 4
        H = (b1 - b0 + 1) * 1024 // ds
        W = (a1 - a0 + 1) * 1024 // ds
        M = np.zeros((H, W), np.float32)
        chunk_area = {}
        for (a, b) in ts:
            td = tile_data(z["map"], a, b)
            if not td or not td[2]:
                continue
            tex, ch, ca = td
            for i, c in enumerate(ch):
                if zone_of(ca[i]) != zid:
                    continue
                iy, ix = divmod(i, 16)
                r0 = ((b - b0) * 1024 + iy * 64) // ds
                c0 = ((a - a0) * 1024 + ix * 64) // ds
                chunk_area[(r0 // 16, c0 // 16)] = ca[i]
                s = None
                for ti, w in c:
                    if tex[ti] in road:
                        s = w.copy() if s is None else s + w
                if s is not None:
                    M[r0:r0 + 16, c0:c0 + 16] = s.reshape(16, 4, 16, 4).mean((1, 3))
        res = ds * PIXEL
        org = ((32 - b0) * TILE, (32 - a0) * TILE)
        mask = M > THRESHOLD
        if mask.sum() < 50:
            stats.append((zid, z["name"], 0))
            continue
        mask = ndimage.binary_closing(mask, structure=np.ones((3, 3), bool), iterations=CLOSE)
        nodes, edges = line_graph(thin(mask, np), res, np)
        if not nodes:
            stats.append((zid, z["name"], 0))
            continue
        keys = {}
        for i, (r, c) in enumerate(nodes):
            wx = org[0] - (r + 0.5) * res
            wy = org[1] - (c + 0.5) * res
            x, y = to_pct(z, wx, wy)
            if not (0 <= x <= 100 and 0 <= y <= 100):
                continue
            a = chunk_area.get((int(r) // 16, int(c) // 16))
            label = (area[a]["AreaName_lang"] if a in area else z["name"]) + " road"
            key = "tx%d_%d" % (zid, len(keys))
            keys[i] = key
            out_nodes[key] = (zid, round(x, 2), round(y, 2), label.replace('"', "'"), wx, wy, z["map"])
        n_e = 0
        length = 0.0
        for a, b in edges:
            if a in keys and b in keys:
                out_edges.append((keys[a], keys[b]))
                n_e += 1
                length += math.hypot(out_nodes[keys[a]][4] - out_nodes[keys[b]][4], out_nodes[keys[a]][5] - out_nodes[keys[b]][5])
        out_zones[zid] = "road textures (client terrain, build %s), positions within about 10 yd" % build.split(".")[-1]
        stats.append((zid, z["name"], len(keys)))
        print("%d %s: %d nodes, %d edges, %d yd" % (zid, z["name"], len(keys), n_e, length), flush=True)
    # join road ends that stop near another road (zone borders, gaps in the paint)
    world = {}
    for k, v in out_nodes.items():
        world[k] = (v[6], v[4], v[5])
    for k, v in hand_nodes.items():
        z = zones.get(v[0])
        if z:
            wx, wy = to_world(z, v[1], v[2])
            world[k] = (z["map"], wx, wy)
    adj = collections.defaultdict(set)
    for a, b in out_edges + hand_edges:
        adj[a].add(b)
        adj[b].add(a)
    comp = {}
    for n in sorted(world):
        if n in comp or n not in adj:
            continue
        st = [n]
        comp[n] = n
        while st:
            u = st.pop()
            for v in adj[u]:
                if v not in comp:
                    comp[v] = n
                    st.append(v)
    joined = 0
    keys_all = sorted(k for k in world if k in comp)
    for m in (0, 1):
        ks = [k for k in keys_all if world[k][0] == m]
        if len(ks) < 2:
            continue
        tree = cKDTree([(world[k][1], world[k][2]) for k in ks])
        for k in sorted(k for k in ks if k in out_nodes and len(adj[k]) == 1):
            dd, jj = tree.query([world[k][1], world[k][2]], k=min(8, len(ks)))
            for d, j in zip(dd, jj):
                if d > JOIN_YD:
                    break
                o = ks[j]
                if comp[o] != comp[k]:
                    out_edges.append((k, o))
                    adj[k].add(o)
                    adj[o].add(k)
                    joined += 1
                    old = comp[o]
                    for n in comp:
                        if comp[n] == old:
                            comp[n] = comp[k]
                    break
    print("joined %d road ends" % joined)
    nodes_txt = ["        " + BEGIN + " (tools/road_textures.py, build %s; do not edit by hand)" % build]
    for k in sorted(out_nodes, key=lambda s: tuple(int(x) for x in s[2:].split("_"))):
        v = out_nodes[k]
        nodes_txt.append('        %s = { %d, %.2f, %.2f, "%s" },' % (k, v[0], v[1], v[2], v[3]))
    nodes_txt.append("        " + END)
    pairs = ['"%s %s"' % e for e in out_edges]
    edges_txt = ["        " + BEGIN]
    for i in range(0, len(pairs), 6):
        edges_txt.append("        " + ", ".join(pairs[i:i + 6]) + ",")
    edges_txt.append("        " + END)
    zone_txt = ["        " + BEGIN]
    for zid in sorted(out_zones):
        zone_txt.append('        [%d] = "%s",' % (zid, out_zones[zid]))
    zone_txt.append("        " + END)
    text = strip_block(text)
    text = insert_before(text, "\n    },\n    nodes = {\n", "\n" + "\n".join(zone_txt))
    text = insert_before(text, "\n    },\n    edges = {\n", "\n" + "\n".join(nodes_txt))
    text = insert_before(text, "\n    },\n}\n\n-- ------------------------------------------------------------------ terrain gate", "\n" + "\n".join(edges_txt))
    text = re.sub(r"clientBuild = \d+,", "clientBuild = %s," % build.split(".")[-1], text, count=1)
    open(args.roads, "w", encoding="utf-8").write(text)
    print("wrote %d nodes, %d edges, %d zones" % (len(out_nodes), len(out_edges), len(out_zones)))
    print("no generated roads:", [(s[0], s[1]) for s in stats if s[2] == 0])


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("cmd", choices=["fetch", "emit"])
    ap.add_argument("--work", required=True)
    ap.add_argument("--build", default="1.60.1.71542")
    ap.add_argument("--roads", default="Questmeister/RoadData.lua")
    args = ap.parse_args()
    {"fetch": cmd_fetch, "emit": cmd_emit}[args.cmd](args)


if __name__ == "__main__":
    main()
