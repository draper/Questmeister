# Releasing Questmeister

Merging to `main` publishes a release when the toc version is new. There is no manual tag step.

## Steps

1. On a branch, bump `## Version` in `Questmeister/Questmeister.toc` to the new four-number version, for example `0.3.0.1`.
2. Add a section to `CHANGELOG.md` titled `## Questmeister 0.3.0.1` with the release notes (see the notes rules below).
3. Open a pull request. Merge it into `main`.
4. Watch the Release workflow in Actions. When it is green, the GitHub release, the tag and the CurseForge file all exist.

## What the workflow does on a push to main

1. Reads `## Version` from the toc and looks for the tag `v<version>`.
2. If the tag already exists, it stops and the run is green. Ordinary commits therefore never upload twice.
3. If the tag is new, it first stops when the repository secret `CURSEFORGE_TOKEN` is empty, so nothing is tagged or released without a way to upload.
4. Runs `tools/precheck.py` and every `tools/test_*.lua` check with Lua 5.1. Any failure stops the run before anything is published.
5. Reads the section for this version from `CHANGELOG.md` and stops if it is missing or empty.
6. Builds `Questmeister-<version>.zip` and checks it: top folder `Questmeister/`, the toc and the player readme present, exactly one key-assignment xml, no tools, backups, nested zips, cache folders or developer readme.
7. Looks up the CurseForge game version for toc Interface 16001, which is `1.60.1`, and requires the single WoW Forever row (type `88568`, id `17053`). It refuses Retail (type `517`, version `12.2.0`) and stops if the id has changed.
8. Creates the annotated tag `v<version>` on the pushed commit and the GitHub release with the zip attached and the changelog section as its notes. A tag made by the workflow does not start another run.
9. Uploads the zip to CurseForge project `1859668` and fails unless the response is JSON with a file `id`.

## CurseForge upload

The request is a multipart POST to `https://wow.curseforge.com/api/projects/1859668/upload-file` with the header `X-Api-Token` and two fields:

- `file`: the zip
- `metadata`: JSON with `changelog` (the changelog section), `changelogType` `markdown`, `displayName` `Questmeister <version>`, `releaseType` (`release` by default; `beta` or `alpha` on a manual run) and `gameVersions` `[17053]`

CurseForge can still hold a new file for its own review after a successful upload. Check the Files tab once after the first upload.

## Customer release label

A push to main is a customer release:

- The annotated tag message is "Questmeister v[version] - Customer Release (CurseForge)".
- The GitHub release is titled "Questmeister [version] (Customer Release)", is not a prerelease and is marked latest.
- The CurseForge upload uses releaseType release. Only a manual run that picks beta or alpha changes that, and then the GitHub release is a prerelease.

## Changelog rules

CurseForge shows raw html and angle brackets as text, and turns a text line followed by a line of dashes into a big heading. The precheck enforces these:

- No angle brackets and no html. Write placeholders as `[faction]`.
- No divider lines made of dashes or equals signs directly under text.
- No third-party addon names, no internal tool names and no wording about how the addon was made.

## Manual fallback

Actions, Release, Run workflow.

- Leave `tag` empty to release the toc version of the chosen branch.
- Enter an existing tag, such as `v0.3.0.0`, to rebuild it and upload again. The tag must match the toc version in that tag's tree.
- `curseforge` turns the CurseForge upload on or off. `release_type` picks release, beta or alpha.

The workflow never moves or recreates an existing tag. If the CurseForge upload fails after the tag and GitHub release were made, fix the cause and run the workflow by hand with that tag.

## One-time setup

Add a repository secret named `CURSEFORGE_TOKEN` holding the CurseForge author upload token (the upload API token sent as `X-Api-Token`, not a Core API key).

## What goes in the zip

Everything under `Questmeister/` except `README.md` (developer notes), dotfiles, `.bak` files, nested zips and cache folders. The top folder inside the zip is `Questmeister/`. Unpack it into `World of Warcraft/_forever_/Interface/AddOns`.
