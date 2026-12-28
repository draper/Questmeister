#!/usr/bin/env python3
"""Repository precheck for Questmeister releases.

Run from the repository root:  python3 tools/precheck.py
Checks the toc, the files that ship, the player readme and the changelog.
Exit code 1 when any check fails.
"""
import os
import re
import subprocess
import sys
from shutil import which

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ADDON = os.path.join(ROOT, "Questmeister")
TOC = os.path.join(ADDON, "Questmeister.toc")

problems = []
passed = 0


def check(cond, message):
    global passed
    if cond:
        passed += 1
    else:
        problems.append(message)
        print("FAIL " + message)


def read(path):
    with open(path, encoding="utf-8", errors="replace") as handle:
        return handle.read()


def toc_fields(text):
    fields = {}
    for line in text.splitlines():
        match = re.match(r"^##\s*([\w-]+):\s*(.*?)\s*$", line)
        if match:
            fields[match.group(1)] = match.group(2)
    return fields


def toc_files(text):
    out = []
    for line in text.splitlines():
        line = line.strip()
        if line and not line.startswith("#"):
            out.append(line.replace("\\", "/"))
    return out


# Names that must never ship. Written in pieces so this file does not trip its own scan.
THIRD_PARTY = [
    "quest" + "ie", "rested" + "xp", "joa" + "na", "shortest ?path ?forever", "open" + "map",
    "wow" + "head", "zy" + "gor", "tom" + "tom",
]
INTERNAL = [
    "grok" + "bot", "companion " + "addon", "debug" + "meister", "layout" + "meister",
    "addon" + "inspector", "dex" + "ter", "mall" + "ory", "mol" + "ly",
    "cla" + "ude", "anthro" + "pic", "open" + "ai", "chat" + "gpt", "cop" + "ilot",
]
# The generated quest tables hold game text, where names such as Mallory belong to game characters.
INTERNAL_GENERATED = [name for name in INTERNAL if not re.search("dex" + "ter|mall" + "ory|mol" + "ly", name)]
AI_WORDS = [r"\bAI\b", r"artificial intelligence", r"\bassistants?\b", r"\bchatbots?\b", r"\bLLM\b"]
DEV_COMMANDS = ["nav" + "debug", "nav" + "rec", "nav" + "mark", "verbose", "/questmeister plan", "/questmeister engine",
                "/questmeister audit", "/questmeister debug", "/qm debug", "walkcheck"]

# --- toc ---------------------------------------------------------------------------------
toc_text = read(TOC)
fields = toc_fields(toc_text)
check(fields.get("Interface") == "16001", "toc Interface is 16001")
check(fields.get("Title") == "Questmeister", "toc Title is Questmeister")
check(fields.get("Author") == "Ed Draper", "toc Author is Ed Draper")
check(re.fullmatch(r"\d+\.\d+\.\d+\.\d+", fields.get("Version", "")) is not None, "toc Version has four numbers")
check(fields.get("SavedVariables") == "QUESTMEISTER_DB", "toc SavedVariables is QUESTMEISTER_DB")
for banned in ("Dependencies", "RequiredDeps", "LoadOnDemand"):
    check(banned not in fields, "toc has no " + banned + " line")
optional = fields.get("OptionalDeps")
check(optional in (None, "TwinmapForever"), "toc OptionalDeps is absent or TwinmapForever")
listed_preview = toc_files(toc_text)
check(listed_preview and listed_preview[-1] == "TwinmapBridge.lua", "toc loads TwinmapBridge.lua last")
check(len(fields.get("Notes", "")) > 20, "toc has a Notes line")

listed = toc_files(toc_text)
missing = [name for name in listed if not os.path.isfile(os.path.join(ADDON, name))]
check(not missing, "every file in the toc exists" + (": " + ", ".join(missing[:5]) if missing else ""))
check(len(listed) == len(set(listed)), "no file is listed twice in the toc")

shipped = []
for folder, _dirs, names in os.walk(ADDON):
    for name in names:
        rel = os.path.relpath(os.path.join(folder, name), ADDON).replace(os.sep, "/")
        shipped.append(rel)
shipped.sort()
lua_unlisted = [rel for rel in shipped if rel.endswith(".lua") and rel not in listed]
check(not lua_unlisted, "every Lua file under Questmeister/ is loaded by the toc" + (": " + ", ".join(lua_unlisted[:5]) if lua_unlisted else ""))
xml_files = [rel for rel in shipped if rel.endswith(".xml")]
check(len(xml_files) == 1, "exactly one key-assignment xml ships")
check("README-public.md" in shipped, "README-public.md is present")
check("qm-icon-64.tga" in shipped, "the icon is present")

# --- shipped file hygiene ----------------------------------------------------------------
dev_files = [rel for rel in shipped if rel == "README.md" or ".bak" in rel.lower() or rel.lower().endswith(".zip")
             or "__pycache__" in rel or rel.startswith(".")]
# README.md is a developer note and is left out of the zip by the release script.
dev_files = [rel for rel in dev_files if rel != "README.md"]
check(not dev_files, "no backups, archives or cache files under Questmeister/")

text_ext = (".lua", ".toc", ".xml", ".md", ".txt")
# License notices and the pin manifest must name the embedded engine's source.
LICENSE_SCAN_SKIP = {
    "LICENSE",
    "THIRD-PARTY-LICENSES.md",
    "Routing/SPF/PINNED.txt",
}
third = re.compile("|".join(THIRD_PARTY), re.I)
internal = re.compile("|".join(INTERNAL), re.I)
internal_generated = re.compile("|".join(INTERNAL_GENERATED), re.I)
ai_words = re.compile("|".join(AI_WORDS))
hits = []
for rel in shipped:
    if not rel.endswith(text_ext) or rel == "README.md" or rel in LICENSE_SCAN_SKIP:
        continue
    # Packed walk-grid and road tables are encoded bytes; a raw substring scan
    # matches accidental letter runs. Boot.lua is Questmeister-owned and is scanned.
    if rel.startswith("Routing/SPF/") and rel != "Routing/SPF/Boot.lua":
        continue
    generated = rel.startswith("Data/Gen/")
    for number, line in enumerate(read(os.path.join(ADDON, rel)).splitlines(), 1):
        if third.search(line) or (internal_generated if generated else internal).search(line):
            hits.append("%s:%d" % (rel, number))
        elif not generated and ai_words.search(line):
            hits.append("%s:%d" % (rel, number))
check(not hits, "no third-party, internal or AI wording in shipped files" + (": " + ", ".join(hits[:8]) if hits else ""))

# --- player readme -----------------------------------------------------------------------
readme = read(os.path.join(ADDON, "README-public.md"))
check("<" not in readme and ">" not in readme, "README-public.md has no angle brackets (the CurseForge page shows them as text)")
bad_cmds = [word for word in DEV_COMMANDS if word in readme]
check(not bad_cmds, "README-public.md lists no developer commands" + (": " + ", ".join(bad_cmds) if bad_cmds else ""))
check("Ed Draper" in readme, "README-public.md credits Ed Draper")

# --- changelog ---------------------------------------------------------------------------
version = fields.get("Version", "")
changelog = read(os.path.join(ROOT, "CHANGELOG.md"))
section = re.search(r"^## Questmeister " + re.escape(version) + r"\s*$(.*?)(?=^## Questmeister |\Z)", changelog, re.M | re.S)
check(section is not None, "CHANGELOG.md has a section for version " + version)
check(section is not None and len(section.group(1).strip()) > 50, "the changelog section for " + version + " is not empty")
check("<" not in changelog and ">" not in changelog, "CHANGELOG.md has no angle brackets or raw html")
lines = changelog.splitlines()
divider_ok = all(i == 0 or lines[i - 1].strip() == "" for i, l in enumerate(lines) if re.fullmatch(r"-{3,}|={3,}", l.strip()))
check(divider_ok, "CHANGELOG.md has no divider line directly under text")
check(not (third.search(changelog) or internal.search(changelog) or ai_words.search(changelog)), "CHANGELOG.md has no third-party, internal or AI wording")

# --- client global writes ----------------------------------------------------------------
boot_path = os.path.join(ADDON, "Routing/SPF/Boot.lua")
boot_src = read(boot_path)
check('if type(CreateFrame) ~= "function" then' in boot_src, "Routing/SPF/Boot.lua gates headless stand-ins on CreateFrame")
for banned in (
    "C_SpellBook = C_SpellBook or",
    "C_Spell = C_Spell or",
    "C_MountJournal = C_MountJournal or",
    "Enum = Enum or",
    "Enum.CompressionMethod = Enum.CompressionMethod or",
    "Enum.UIMapType = Enum.UIMapType or",
):
    check(banned not in boot_src, "Routing/SPF/Boot.lua does not use " + banned)

BLIZZARD_SETGLOBAL = re.compile(
    r"^(Enum|UNKNOWN|canaccessvalue|CreateVector2D|UIParent|CreateFrame|geterrorhandler|"
    r"C_[A-Za-z0-9_]+|CompactUnitFrame.*|EditMode.*|Unit[A-Z].*|Get[A-Z].*)$"
)
luac_bin = which("luac5.1") or which("luac")
blizzard_writes = []
if luac_bin:
    setglobal = re.compile(r"SETGLOBAL\s+.*?;\s+(\S+)")
    for rel in listed:
        if not rel.endswith(".lua"):
            continue
        path = os.path.join(ADDON, rel)
        try:
            listing = subprocess.check_output([luac_bin, "-l", "-l", "-p", path], stderr=subprocess.STDOUT, text=True)
        except (OSError, subprocess.CalledProcessError) as err:
            blizzard_writes.append(rel + " (luac failed: " + str(err)[:80] + ")")
            continue
        for name in setglobal.findall(listing):
            if BLIZZARD_SETGLOBAL.match(name) and rel != "Routing/SPF/Boot.lua":
                blizzard_writes.append(rel + " SETGLOBAL " + name)
    check(not blizzard_writes, "toc Lua files other than Routing/SPF/Boot.lua write no Blizzard globals"
          + (": " + ", ".join(blizzard_writes[:8]) if blizzard_writes else ""))
else:
    check(False, "luac5.1 is available to audit SETGLOBAL writes")


# Lua checks that must pass before a build: an explicit player route stays
# while Guide me is guiding, faction resolution keeps Horde picks at 0 for an
# Alliance character, and /qm nav 21 81 in Desolace draws a route.
lua_bin = which("lua5.1") or which("lua")
# --- single source of truth for race-to-faction mapping ----------------------------------
races_lua_path = os.path.join(ADDON, "Data", "Races.lua")
check(os.path.isfile(races_lua_path), "Data/Races.lua exists as the single race-to-faction source")
if os.path.isfile(races_lua_path):
    sys.path.insert(0, os.path.join(ROOT, "tools"))
    import build_data_tier as _bdt
    _entries = _bdt.load_races_lua(races_lua_path)
    _a_only = [e["token"] for e in _entries if e["sides"] == "A"]
    _h_only = [e["token"] for e in _entries if e["sides"] == "H"]
    _both = [e["token"] for e in _entries if e["sides"] == "AH"]
    check(len(_a_only) >= 4 and len(_h_only) >= 4 and len(_both) >= 1,
          "Data/Races.lua defines Alliance, Horde, and dual-faction races")
    check(_bdt.RACE_SIDES == {e["token"]: e["sides"] for e in _entries},
          "tools/build_data_tier.py matches Data/Races.lua with no drift")
    dup_race_files = []
    scan_roots = [
        (ADDON, ("Data/Gen/", "Data/Races.lua")),
        (os.path.join(ROOT, "tools"), ("test_", "precheck.py", "data_tier/")),
    ]
    for base_dir, skips in scan_roots:
        for folder, _dirs, names in os.walk(base_dir):
            for name in names:
                if not name.endswith((".lua", ".py")):
                    continue
                full = os.path.join(folder, name)
                rel = os.path.relpath(full, base_dir).replace(os.sep, "/")
                if any(rel == s or rel.startswith(s) for s in skips):
                    continue
                src = read(full)
                a_hits = sum(1 for tok in _a_only if re.search(r'["\x27]' + re.escape(tok) + r'["\x27]', src))
                h_hits = sum(1 for tok in _h_only if re.search(r'["\x27]' + re.escape(tok) + r'["\x27]', src))
                if a_hits >= len(_a_only) or h_hits >= len(_h_only):
                    dup_race_files.append(os.path.relpath(full, ROOT).replace(os.sep, "/"))
    check(not dup_race_files, "no second race-to-faction list outside Questmeister/Data/Races.lua"
          + (": " + ", ".join(dup_race_files) if dup_race_files else ""))


LUA_GATES = [
    "tools/test_explicit_nav.lua",
    "tools/test_faction_resolution.lua",
    "tools/test_skyborne_eligibility.lua",
    "tools/test_nav_smoke.lua",
    "tools/test_review_regressions.lua",
    "tools/test_harness_self.lua",
]
if not lua_bin:
    check(False, "lua5.1 is available to run the nav and faction checks")
else:
    for rel in LUA_GATES:
        path = os.path.join(ROOT, rel)
        if not os.path.isfile(path):
            check(False, rel + " exists")
            continue
        try:
            run = subprocess.run([lua_bin, path, ROOT], cwd=ROOT, stdout=subprocess.PIPE,
                                 stderr=subprocess.STDOUT, text=True, timeout=600)
            out = run.stdout or ""
            good = run.returncode == 0 and "failed=0" in out
        except (OSError, subprocess.TimeoutExpired) as err:
            out = str(err)
            good = False
        check(good, rel + " passes")
        if not good:
            for line in out.splitlines():
                if line.startswith("FAIL") or line.startswith("RESULT") or "error" in line.lower():
                    print("  " + line)

print("precheck: %d passed, %d failed" % (passed, len(problems)))
sys.exit(1 if problems else 0)
