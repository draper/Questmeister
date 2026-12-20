# Questmeister

Quest optimizer addon for WoW Forever (interface 16001). The addon itself lives in the `Questmeister/` folder. Player documentation is in `Questmeister/README-public.md`.

## Checks

Run every check from the repository root:

```
python3 tools/precheck.py
for t in tools/test_*.lua; do lua5.1 "$t" . || break; done
```

## Releasing

See `RELEASE.md`. A push to `main` with a new `## Version` in `Questmeister/Questmeister.toc` builds the zip, creates the tag and GitHub release, and uploads to CurseForge. Release notes come from `CHANGELOG.md`.
