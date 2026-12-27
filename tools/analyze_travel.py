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


BASE_SPEED = 7.0
BUFF_RATIO = 1.20
MOUNT_RATIO = 1.55


def majority_mounted(samples):
    votes = [s.get("mounted") for s in samples or [] if s.get("mounted") is not None]
    if not votes:
        return None
    return sum(1 for v in votes if v) * 2 >= len(votes)


def median(values):
    values = sorted(v for v in values if v is not None)
    if not values:
        return None
    mid = len(values) // 2
    if len(values) % 2:
        return values[mid]
    return (values[mid - 1] + values[mid]) / 2.0


def sample_speed(sample):
    return num(sample.get("runSpeed")) or num(sample.get("speed"))


def sample_has_aura_data(sample):
    return "aura" in sample


def sample_move_class(sample, use_aura):
    if sample.get("taxi") or sample.get("flying"):
        return "taxi"
    if sample.get("mounted"):
        return "mounted"
    if use_aura:
        aura = sample.get("aura")
        if isinstance(aura, str) and aura != "":
            return "buffed"
        return "base"
    speed = sample_speed(sample)
    if speed is None:
        return "base"
    ratio = speed / BASE_SPEED
    if ratio >= MOUNT_RATIO:
        return "mounted"
    if ratio >= BUFF_RATIO:
        return "buffed"
    return "base"


def classify_leg(leg, samples):
    if (leg.get("legType") or leg.get("how")) == "flight" or leg.get("verb") == "fly":
        return "taxi/flight"
    use_aura = bool(leg.get("auraScan")) or any(sample_has_aura_data(s) for s in samples or [])
    classes = [sample_move_class(s, use_aura) for s in samples or []]
    if not classes:
        if majority_mounted(samples):
            return "mounted"
        return "on-foot base"
    taxi_n = sum(1 for c in classes if c == "taxi")
    if taxi_n * 2 >= len(classes):
        return "taxi/flight"
    kinds = set(c for c in classes if c != "taxi")
    if len(kinds) > 1:
        return "mixed"
    only = next(iter(kinds)) if kinds else "base"
    if only == "mounted":
        return "mounted"
    if only == "buffed":
        return "on-foot buffed"
    return "on-foot base"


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
        "%-4s %-8s %-16s %-16s %8s %8s %8s %8s %8s %8s %8s"
        % ("id", "outcome", "zone", "class", "pred_yd", "path_yd", "line_yd", "pred_s", "elapsed", "yd_err%", "s_err%")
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
        observed = [sample_speed(s) for s in samples]
        move_class = classify_leg(leg, samples)
        row = {
            "id": leg.get("id"),
            "outcome": leg.get("outcome") or "unknown",
            "legType": leg.get("legType") or leg.get("how") or "unknown",
            "zone": leg.get("zone") or (samples[0].get("zone") if samples else None) or "unknown",
            "mounted": "mounted" if mounted else ("foot" if mounted is False else "unknown"),
            "moveClass": move_class,
            "predYards": pred_yd,
            "pathYards": path,
            "straightYards": straight,
            "predSeconds": pred_s,
            "elapsed": elapsed,
            "ydErr": error_pct(pred_yd, path if path else None),
            "sErr": error_pct(pred_s, elapsed),
            "pathOverLine": (path / straight) if path and straight else None,
            "speed": (path / elapsed) if path and elapsed else None,
            "medianSpeed": num(leg.get("medianSpeed")) or median(observed),
            "buffFrac": num(leg.get("buffFrac")),
            "mountFrac": num(leg.get("mountFrac")),
            "predSpeed": num(leg.get("predSpeed")),
        }
        rows.append(row)
        print(
            "%-4s %-8s %-16s %-8s %8s %8s %8s %8s %8s %8s %8s"
            % (
                row["id"],
                row["outcome"],
                (row["zone"] or "")[:16],
                row["moveClass"],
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
    dump("by movement class", "moveClass")

    print()
    print("suggested calibration")
    zones = summarize(arrived or rows, "zone")
    for name in sorted(zones, key=lambda s: str(s)):
        ratio = mean([g["pathOverLine"] for g in zones[name]])
        if ratio:
            print("  zone %s: multiply straight-line yards by %.3f" % (name, ratio))
    class_groups = summarize(arrived or rows, "moveClass")
    for name in ("on-foot base", "on-foot buffed", "mounted", "mixed", "taxi/flight"):
        group = class_groups.get(name) or []
        if not group:
            continue
        speed = mean([g["speed"] for g in group])
        print(
            "  %s: n=%d  path/line %s  effective speed %s yd/s  yd_err %s%%  s_err %s%%"
            % (
                name,
                len(group),
                fmt(mean([g["pathOverLine"] for g in group]), 3),
                fmt(speed, 2),
                fmt(mean([g["ydErr"] for g in group]), 1),
                fmt(mean([g["sErr"] for g in group]), 1),
            )
        )
    base = class_groups.get("on-foot base") or []
    if base:
        speed = mean([g["speed"] for g in base])
        if speed:
            print("  base on-foot calibration speed: %.2f yd/s (%.0f yd/min)" % (speed, speed * 60))
        time_ratio = mean([(r["elapsed"] / r["predSeconds"]) for r in base if r["elapsed"] and r["predSeconds"]])
        yard_ratio = mean([(r["pathYards"] / r["predYards"]) for r in base if r["pathYards"] and r["predYards"]])
        if time_ratio:
            print("  base on-foot time scale (elapsed / predicted): %.3f" % time_ratio)
        if yard_ratio:
            print("  base on-foot distance scale (actual path / predicted yards): %.3f" % yard_ratio)
    buffed = class_groups.get("on-foot buffed") or []
    if buffed:
        speed = mean([g["speed"] for g in buffed])
        if speed:
            print("  buffed on-foot speed (kept separate): %.2f yd/s (%.0f yd/min)" % (speed, speed * 60))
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
