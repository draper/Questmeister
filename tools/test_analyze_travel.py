#!/usr/bin/env python3
"""Check travel-leg classification against the synthetic SavedVariables fixture."""
from __future__ import annotations

import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "tools"))
import analyze_travel as travel

FIXTURE = os.path.join(ROOT, "tools", "fixtures", "travel_record_synthetic.lua")
failed = 0
passed = 0


def ok(cond, name):
    global failed, passed
    if cond:
        passed += 1
        print("PASS " + name)
    else:
        failed += 1
        print("FAIL " + name)


def main():
    rec, legs = travel.load_saved(FIXTURE)
    by_id = {leg.get("id"): leg for leg in legs}
    ok(len(legs) == 6, "fixture has six legs")

    def klass(leg_id):
        leg = by_id[leg_id]
        samples = leg.get("samples") or []
        return travel.classify_leg(leg, samples)

    ok(klass(1) == "on-foot base", "legacy on-foot leg falls back to the base speed band")
    ok(klass(2) == "mounted", "legacy mounted leg falls back to the mounted speed band")
    ok(klass(3) == "on-foot base", "legacy skip leg stays on-foot base")
    ok(klass(4) == "on-foot buffed", "Cheetah leg classifies as on-foot buffed")
    ok(klass(5) == "mixed", "half-Cheetah leg classifies as mixed")
    ok(klass(6) == "on-foot buffed", "second Cheetah leg classifies as on-foot buffed")

    # Aura tags win over a base-looking speed.
    tagged = {
        "auraScan": True,
        "samples": [
            {"mounted": False, "speed": 7, "runSpeed": 7, "aura": "cheetah"},
            {"mounted": False, "speed": 7, "runSpeed": 7, "aura": "cheetah"},
        ],
    }
    ok(travel.classify_leg(tagged, tagged["samples"]) == "on-foot buffed", "aura tags beat a base speed reading")

    print("%d passed, %d failed" % (passed, failed))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
