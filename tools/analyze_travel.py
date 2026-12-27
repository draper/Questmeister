#!/usr/bin/env python3
"""Compare recorded route legs with the optimizer's predicted yards and seconds.

Reads a Questmeister SavedVariables file (QUESTMEISTER_DB.travelRecord) and prints
per-leg error plus calibration factors by zone, leg type, and mount state.

Usage:
  python3 tools/analyze_travel.py path/to/Questmeister.lua
  python3 tools/analyze_travel.py tools/fixtures/travel_record_synthetic.lua
"""
from __future__ import annotations

import argparse
import math
import os
import re
import sys
from collections import defaultdict


TOKEN = re.compile(
    r"""
    \s+
  | --[^\n]*
  | "(?:\\.|[^"\\])*"
  | '(?:\\.|[^'\\])*'
  | -?\d+\.\d+(?:[eE][+-]?\d+)?
  | -?\d+(?:[eE][+-]?\d+)?
  | [A-Za-z_][A-Za-z0-9_]*
  | .
    """,
    re.VERBOSE,
)


class Parser:
    def __init__(self, text):
        self.tokens = [t for t in TOKEN.findall(text) if t.strip() and not t.startswith("--")]
        self.i = 0

    def peek(self):
        return self.tokens[self.i] if self.i < len(self.tokens) else None

    def take(self, expect=None):
        tok = self.peek()
        if tok is None:
            raise ValueError("unexpected end of SavedVariables")
        if expect is not None and tok != expect:
            raise ValueError("expected %r, got %r" % (expect, tok))
        self.i += 1
        return tok

    def parse_value(self):
        tok = self.peek()
        if tok is None:
            raise ValueError("expected a value")
        if tok == "{":
            return self.parse_table()
        if tok in ("true", "false"):
            self.take()
            return tok == "true"
        if tok == "nil":
            self.take()
            return None
        if tok[0] in "\"'":
            self.take()
            return bytes(tok[1:-1], "utf-8").decode("unicode_escape")
        if re.fullmatch(r"-?\d+\.\d+(?:[eE][+-]?\d+)?|-?\d+(?:[eE][+-]?\d+)?", tok):
            self.take()
            return float(tok) if ("." in tok or "e" in tok or "E" in tok) else int(tok)
        raise ValueError("unexpected token %r" % tok)

    def parse_table(self):
        self.take("{")
        array = []
        mapping = {}
        next_index = 1
        while self.peek() != "}":
            if self.peek() == "[":
                self.take("[")
                key = self.parse_value()
                self.take("]")
                self.take("=")
                mapping[key] = self.parse_value()
            elif self.peek() and re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*", self.peek()) and self.tokens[self.i + 1] == "=":
                key = self.take()
                self.take("=")
                mapping[key] = self.parse_value()
            else:
                array.append(self.parse_value())
                mapping[next_index] = array[-1]
                next_index += 1
            if self.peek() == ",":
                self.take(",")
        self.take("}")
        if mapping and not array:
            if all(isinstance(k, int) for k in mapping):
                keys = sorted(mapping)
                if keys == list(range(1, len(keys) + 1)):
                    return [mapping[k] for k in keys]
            return mapping
        if array and not any(not isinstance(k, int) for k in mapping):
            return array
        if array:
            for i, value in enumerate(array, 1):
                mapping.setdefault(i, value)
        return mapping

    def parse_file(self):
        env = {}
        while self.peek() is not None:
            name = self.take()
            if not re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*", name):
                raise ValueError("expected a SavedVariables name, got %r" % name)
            self.take("=")
            env[name] = self.parse_value()
        return env


def load_saved(path):
    with open(path, encoding="utf-8", errors="replace") as handle:
        text = handle.read()
    env = Parser(text).parse_file()
    db = env.get("QUESTMEISTER_DB")
    if not isinstance(db, dict):
        raise SystemExit("no QUESTMEISTER_DB table in %s" % path)
    rec = db.get("travelRecord")
    if not isinstance(rec, dict):
        raise SystemExit("no travelRecord table in %s" % path)
    legs = rec.get("legs") or []
    if isinstance(legs, dict):
        legs = [legs[k] for k in sorted(legs) if isinstance(k, int)]
    return rec, legs


def num(v):
    if isinstance(v, bool) or v is None:
        return None
    if isinstance(v, (int, float)):
        return float(v)
    return None


def dist(a, b):
    if not a or not b:
        return None
    ax, ay, aw = num(a.get("wx")), num(a.get("wy")), a.get("wi")
    bx, by, bw = num(b.get("wx")), num(b.get("wy")), b.get("wi")
    if ax is None or ay is None or bx is None or by is None:
        return None
    if aw is not None and bw is not None and aw != bw:
        return None
    return math.hypot(ax - bx, ay - by)


def path_yards(samples):
    total = 0.0
    prev = None
    for sample in samples or []:
        if prev is not None:
            step = dist(prev, sample)
            if step is not None:
                total += step
        prev = sample
    return total


def majority_mounted(samples):
    votes = [s.get("mounted") for s in samples or [] if s.get("mounted") is not None]
    if not votes:
        return None
    return sum(1 for v in votes if v) * 2 >= len(votes)


def error_pct(pred, actual):
    if pred is None or actual is None or actual == 0:
        return None
    return (pred - actual) / actual * 100.0


def fmt(v, digits=1):
    if v is None:
        return "-"
    return ("%." + str(digits) + "f") % v


def summarize(rows, key):
    groups = defaultdict(list)
    for row in rows:
        groups[row.get(key) or "unknown"].append(row)
    return groups


def mean(values):
    values = [v for v in values if v is not None]
    if not values:
        return None
    return sum(values) / len(values)


def report(path):
    rec, legs = load_saved(path)
    print("file: %s" % path)
    print("recording on: %s" % ("yes" if rec.get("on") else "no"))
    print("legs: %d" % len(legs))
    print()
    print(
        "%-4s %-8s %-16s %-8s %8s %8s %8s %8s %8s %8s %8s"
        % ("id", "outcome", "zone", "mount", "pred_yd", "path_yd", "line_yd", "pred_s", "elapsed", "yd_err%", "s_err%")
    )
    rows = []
    for leg in legs:
        samples = leg.get("samples") or []
        if isinstance(samples, dict):
            samples = [samples[k] for k in sorted(samples) if isinstance(k, int)]
        path = path_yards(samples)
        straight = num(leg.get("straightYards"))
        if straight is None and samples:
            straight = dist(samples[0], samples[-1])
        if straight is None:
            straight = dist(leg.get("start"), leg.get("target"))
        elapsed = num(leg.get("elapsed"))
        if elapsed is None and samples and num(samples[0].get("t")) is not None and num(samples[-1].get("t")) is not None:
            elapsed = num(samples[-1].get("t")) - num(samples[0].get("t"))
        pred_yd = num(leg.get("predYards"))
        pred_s = num(leg.get("predSeconds"))
        mounted = majority_mounted(samples)
        row = {
            "id": leg.get("id"),
            "outcome": leg.get("outcome") or "unknown",
            "legType": leg.get("legType") or leg.get("how") or "unknown",
            "zone": leg.get("zone") or (samples[0].get("zone") if samples else None) or "unknown",
            "mounted": "mounted" if mounted else ("foot" if mounted is False else "unknown"),
            "predYards": pred_yd,
            "pathYards": path,
            "straightYards": straight,
            "predSeconds": pred_s,
            "elapsed": elapsed,
            "ydErr": error_pct(pred_yd, path if path else None),
            "sErr": error_pct(pred_s, elapsed),
            "pathOverLine": (path / straight) if path and straight else None,
            "speed": (path / elapsed) if path and elapsed else None,
        }
        rows.append(row)
        print(
            "%-4s %-8s %-16s %-8s %8s %8s %8s %8s %8s %8s %8s"
            % (
                row["id"],
                row["outcome"],
                (row["zone"] or "")[:16],
                row["mounted"],
                fmt(pred_yd, 0),
                fmt(path, 0),
                fmt(straight, 0),
                fmt(pred_s, 0),
                fmt(elapsed, 0),
                fmt(row["ydErr"], 1),
                fmt(row["sErr"], 1),
            )
        )

    arrived = [r for r in rows if r["outcome"] == "arrive"]
    print()
    print("arrived legs: %d of %d" % (len(arrived), len(rows)))
    if arrived:
        print(
            "mean distance error %s%%, mean time error %s%%"
            % (fmt(mean([r["ydErr"] for r in arrived]), 1), fmt(mean([r["sErr"] for r in arrived]), 1))
        )

    def dump(title, key):
        print()
        print(title)
        groups = summarize(arrived or rows, key)
        for name in sorted(groups, key=lambda s: str(s)):
            group = groups[name]
            print(
                "  %s: n=%d  path/line %s  speed %s yd/s  yd_err %s%%  s_err %s%%"
                % (
                    name,
                    len(group),
                    fmt(mean([g["pathOverLine"] for g in group]), 3),
                    fmt(mean([g["speed"] for g in group]), 2),
                    fmt(mean([g["ydErr"] for g in group]), 1),
                    fmt(mean([g["sErr"] for g in group]), 1),
                )
            )

    dump("by leg type", "legType")
    dump("by zone", "zone")
    dump("by mount state", "mounted")

    print()
    print("suggested calibration")
    zones = summarize(arrived or rows, "zone")
    for name in sorted(zones, key=lambda s: str(s)):
        ratio = mean([g["pathOverLine"] for g in zones[name]])
        if ratio:
            print("  zone %s: multiply straight-line yards by %.3f" % (name, ratio))
    for label, group in (("on foot", [r for r in (arrived or rows) if r["mounted"] == "foot"]),
                         ("mounted", [r for r in (arrived or rows) if r["mounted"] == "mounted"])):
        speed = mean([g["speed"] for g in group])
        if speed:
            print("  %s effective speed: %.2f yd/s (%.0f yd/min)" % (label, speed, speed * 60))
    time_ratio = mean(
        [(r["elapsed"] / r["predSeconds"]) for r in (arrived or rows) if r["elapsed"] and r["predSeconds"]]
    )
    if time_ratio:
        print("  time scale (elapsed / predicted): %.3f" % time_ratio)
    yard_ratio = mean(
        [(r["pathYards"] / r["predYards"]) for r in (arrived or rows) if r["pathYards"] and r["predYards"]]
    )
    if yard_ratio:
        print("  distance scale (actual path / predicted yards): %.3f" % yard_ratio)
    return 0


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("savedvariables", help="Questmeister.lua SavedVariables path")
    args = parser.parse_args(argv)
    if not os.path.isfile(args.savedvariables):
        raise SystemExit("file not found: %s" % args.savedvariables)
    return report(args.savedvariables)


if __name__ == "__main__":
    sys.exit(main())
