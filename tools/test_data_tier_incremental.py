#!/usr/bin/env python3
"""Incremental and cross-check tests for tools/build_data_tier.py (Phase 2).

Works on copies in a temporary folder; the repo's generated files are not touched.
Usage: python tools/test_data_tier_incremental.py [repo]
Python 3.8+, standard library only.
"""
import hashlib
import os
import shutil
import subprocess
import sys
import tempfile
import time

REPO = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else ".")
GEN = os.path.join(REPO, "tools", "build_data_tier.py")
passed, failed = 0, 0


def ok(cond, msg):
    global passed, failed
    if cond:
        passed += 1
    else:
        failed += 1
        print("FAIL " + msg)


def run(args):
    t = time.perf_counter()
    p = subprocess.run([sys.executable, GEN] + args, capture_output=True, text=True)
    ms = (time.perf_counter() - t) * 1000
    return p.returncode, p.stdout + p.stderr, ms


def snapshot(d):
    out = {}
    if os.path.isdir(d):
        for n in sorted(os.listdir(d)):
            path = os.path.join(d, n)
            with open(path, "rb") as f:
                out[n] = (hashlib.sha256(f.read()).hexdigest(), os.stat(path).st_mtime_ns)
    return out


def changed(a, b):
    return sorted(n for n in set(a) | set(b) if a.get(n, (None,))[0] != b.get(n, (None,))[0])


def touched(a, b):
    return sorted(n for n in b if n not in a or a[n][1] != b[n][1])


def report_rows(cache, q):
    path = os.path.join(cache, "data_crosscheck_report.tsv")
    if not os.path.isfile(path):
        return []
    rows = []
    with open(path, encoding="utf-8") as f:
        for line in f:
            p = line.rstrip("\n").split("\t")
            if len(p) > 1 and p[1] == str(q):
                rows.append(p)
    return rows


def main():
    tmp = tempfile.mkdtemp(prefix="qm_data_tier_")
    try:
        cap = os.path.join(tmp, "captures.tsv")
        ovr = os.path.join(tmp, "overrides.tsv")
        shutil.copy(os.path.join(REPO, "tools", "data_tier", "overrides.tsv"), ovr)
        with open(cap, "w", encoding="utf-8", newline="\n") as f:
            f.write("# questId\tevent\tlevel\tnpcId\txp\tmap\tx\ty\n")
            f.write("683\toffered\t30\t2092\t0\t1455\t63.8\t67.8\n")
            f.write("683\tturnin\t30\t2092\t900\t1455\t39.4\t55.8\n")
            f.write("700\toffered\t30\t2093\t0\t1453\t50.0\t50.0\n")
        refs = os.path.join(os.path.dirname(REPO), "gen-cache", "refs.json")
        base = ["--captures", cap, "--overrides", ovr, "--refs-config", refs]

        # 1. Deterministic output: two full builds into separate folders are byte-identical.
        a_out, b_out = os.path.join(tmp, "A"), os.path.join(tmp, "B")
        rc1, o1, t_full1 = run(base + ["--full", "--out", a_out, "--cache", os.path.join(tmp, "cA")])
        rc2, o2, t_full2 = run(base + ["--full", "--out", b_out, "--cache", os.path.join(tmp, "cB")])
        ok(rc1 == 0 and rc2 == 0, "full builds succeed (exit %d, %d)\n%s%s" % (rc1, rc2, o1, o2))
        sa, sb = snapshot(a_out), snapshot(b_out)
        ok(len(sa) > 0 and {k: v[0] for k, v in sa.items()} == {k: v[0] for k, v in sb.items()},
           "two full builds are byte-identical")
        ca = snapshot(os.path.join(tmp, "cA"))
        cb = snapshot(os.path.join(tmp, "cB"))
        for n in ("data_crosscheck_report.txt", "data_crosscheck_report.tsv", "scan_targets.tsv"):
            ok(n in ca and ca[n][0] == cb.get(n, (None,))[0], n + " is byte-identical across builds")
        print("full build: %.1f ms, %.1f ms; %d generated files" % (t_full1, t_full2, len(sa)))

        # 2. Incremental no-op: nothing changed, reference pass skipped, 0 files rewritten.
        time.sleep(0.02)
        rc, out, t_noop = run(base + ["--out", a_out, "--cache", os.path.join(tmp, "cA")])
        sa2 = snapshot(a_out)
        ok(rc == 0, "no-op run exits 0")
        ok("no-op" in out and "reference pass skipped" in out, "no-op run skips the reference pass: " + out.strip())
        ok(changed(sa, sa2) == [] and touched(sa, sa2) == [], "no-op run rewrites 0 files")
        print("incremental no-op: %.1f ms" % t_noop)

        # 3. Single-zone capture change: update quest 683's coords inside Ironforge (1455).
        with open(cap, "w", encoding="utf-8", newline="\n") as f:
            f.write("# questId\tevent\tlevel\tnpcId\txp\tmap\tx\ty\n")
            f.write("683\toffered\t30\t2092\t0\t1455\t64.5\t68.0\n")
            f.write("683\tturnin\t30\t2092\t900\t1455\t39.4\t55.8\n")
            f.write("700\toffered\t30\t2093\t0\t1453\t50.0\t50.0\n")
        time.sleep(0.02)
        rc, out, t_zone = run(base + ["--out", a_out, "--cache", os.path.join(tmp, "cA")])
        sa3 = snapshot(a_out)
        ok(rc == 0, "single-zone change build exits 0: " + out.strip())
        ok(changed(sa2, sa3) == ["Zone_1455.lua"], "single-zone change rewrites only Zone_1455.lua: %s" % changed(sa2, sa3))
        ok(touched(sa2, sa3) == ["Zone_1455.lua"], "single-zone change touches only Zone_1455.lua: %s" % touched(sa2, sa3))
        print("single-zone regen: %.1f ms" % t_zone)

        # Moving quest 700 to a different zone rewrites the two shards and the lookups.
        with open(cap, "w", encoding="utf-8", newline="\n") as f:
            f.write("# questId\tevent\tlevel\tnpcId\txp\tmap\tx\ty\n")
            f.write("683\toffered\t30\t2092\t0\t1455\t64.5\t68.0\n")
            f.write("683\tturnin\t30\t2092\t900\t1455\t39.4\t55.8\n")
            f.write("700\toffered\t30\t2093\t0\t1440\t50.0\t50.0\n")
        rc, out, _ = run(base + ["--out", a_out, "--cache", os.path.join(tmp, "cA")])
        sa4 = snapshot(a_out)
        ch = changed(sa3, sa4)
        ok("Zone_1453.lua" in ch and "Zone_1440.lua" in ch and "Lookups.lua" in ch,
           "moving a giver to another zone updates shards and lookups: %s" % ch)

        # 4. Quest 1179 availability cross-check.
        rows = report_rows(os.path.join(tmp, "cA"), 1179)
        ok(any(r[0] == "OVERRIDE" and r[2] == "available" for r in rows),
           "1179 resolves to OVERRIDE with the reviewed overrides.tsv row: %s" % rows)
        empty = os.path.join(tmp, "empty.tsv")
        with open(empty, "w") as f:
            f.write("# no rows\n")
        h_out, h_cache = os.path.join(tmp, "H"), os.path.join(tmp, "cH")
        rc, out, _ = run(["--captures", cap, "--overrides", empty, "--refs-config", refs,
                          "--full", "--out", h_out, "--cache", h_cache])
        rows = report_rows(h_cache, 1179)
        ok(rc == 1, "build without the reviewed row exits 1 (got %d)" % rc)
        ok(any(r[0] == "HARD" and r[2] == "available" for r in rows),
           "1179 is HARD without a reviewed row: %s" % rows)
        unrev = os.path.join(tmp, "unreviewed.tsv")
        with open(unrev, "w") as f:
            f.write("1179\tavailable\tyes\tno\t2026-12-17\tnot reviewed yet\n")
        rc, out, _ = run(["--captures", cap, "--overrides", unrev, "--refs-config", refs,
                          "--full", "--out", h_out, "--cache", h_cache])
        rows = report_rows(h_cache, 1179)
        ok(rc == 1 and any(r[0] == "HARD" for r in rows), "1179 stays HARD with an unreviewed row")

        # 5. Generated files load in Lua 5.1 (tools/test_data_tier.lua on the committed output).
        lua = shutil.which("lua5.1")
        if lua:
            p = subprocess.run([lua, os.path.join(REPO, "tools", "test_data_tier.lua"), REPO],
                               capture_output=True, text=True)
            ok(p.returncode == 0, "Lua checks pass: " + (p.stdout + p.stderr).strip())
            print("lua: " + p.stdout.strip())
    finally:
        shutil.rmtree(tmp, ignore_errors=True)
    print("%d passed, %d failed" % (passed, failed))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
