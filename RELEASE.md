# Releasing Questmeister

Merge the release workflow onto `main` before the first tag. GitHub reads the workflow from the tagged commit, so the tag has to sit on a commit that already contains `.github/workflows/release.yml`.

Nothing in a normal tag push is sent to CurseForge.

## Steps

1. Bump `## Version` in `Questmeister/Questmeister.toc` to the new number, for example `0.2.7.0`. Commit that and push it to `main`.
2. Create a tag named `v` plus the same number, and push only that tag:

   ```
   git tag v0.2.7.0
   git push origin v0.2.7.0
   ```

3. Wait for the Release workflow. It stops if the tag and the toc version differ. `v0.2.7.0` matches `## Version: 0.2.7.0`.
4. Open the GitHub Release for that tag and download `Questmeister-<version>.zip`. The top folder inside the zip is `Questmeister/`. Unpack it into `World of Warcraft/_forever_/Interface/AddOns`, so the toc path is `AddOns/Questmeister/Questmeister.toc`.
5. Put that same zip on CurseForge (project 1859668). Do it by hand, or use the optional workflow switch once a token is stored (see below).

You can also run the workflow by hand: Actions, Release, Run workflow. Type an existing tag. Leave the CurseForge switch off unless you mean to publish. A manual run does not create a tag.

## What the workflow does

1. Checks out the tag.
2. Compares the tag with `## Version` and stops with both numbers if they differ.
3. Runs `tools/precheck.py` when that file exists. It is not in the repo today, so the step says so and moves on.
4. Runs every `tools/test_*.lua` check with Lua 5.1. The other Python files under `tools/` build data or art, so they are not release checks.
5. Builds `Questmeister-<version>.zip`.
6. Opens a GitHub Release for the tag, or refreshes the zip on that release if one is already there. It will not create a tag.
7. Uploads to CurseForge only for a manual run with the CurseForge switch on. A tag push skips that step.

## What goes in the zip

The archive's top folder is `Questmeister/`. At 0.2.6.8 that folder holds these player files:

- `Questmeister.toc`
- `README-public.md`
- `qm-icon-64.tga`
- the key-assignment XML (one `.xml` beside the toc; the client loads it on its own)
- Lua files: `About.lua`, `Buttons.lua`, `Chrome.lua`, `Core.lua`, `Flight.lua`, `FlightData.lua`, `Guide.lua`, `Lanes.lua`, `Lodestar.lua`, `Minimap.lua`, `NavBar.lua`, `Navigation.lua`, `Panel.lua`, `PickList.lua`, `Picker.lua`, `Popup.lua`, `QuestLog.lua`, `QuestTimes.lua`, `RoadData.lua`, `Routing.lua`, `SeenData.lua`, `Slash.lua`, `TurnIns.lua`, `ZoneFeed.lua`
- `media/fill.tga`, `media/glyph-pick.tga`, `media/glyph-quest.tga`, `media/glyph-turn.tga`, `media/inset.tga`, `media/neon-glow.tga`, `media/neon-rim.tga`, `media/qm-circle.tga`, `media/qm-diamond.tga`, `media/qm-dot.tga`, `media/qm-ring.tga`, `media/scroll-thumb.tga`, `media/scroll-thumb-hot.tga`, `media/scroll-track.tga`, `media/underline.tga`, `media/wash.tga`

A later file under `Questmeister/` is packed too, except the items below.

## What stays out

- `README.md` (dev notes)
- `tools/` (checks and generators)
- backups whose names contain `.bak`
- `*.zip`
- cache folders, if any are added later
- this guide and the workflow files

## CurseForge

The live project page currently files `Questmeister-0.2.6.7.zip` under WoW Retail, game version `12.2.0`. The addon targets WoW Forever, interface `16001`, which is game version `1.60.1`. Upload the new zip for Forever `1.60.1`, not Retail `12.2.0`.

By hand: on the project, upload `Questmeister-<version>.zip` and choose the Forever game version `1.60.1`.

Optional workflow upload:

1. On CurseForge, create an author API token (the upload API token, sent as `X-Api-Token`). This is not a Core API key.
2. In the GitHub repo, add a secret named `CURSEFORGE_TOKEN` with that token.
3. Run the workflow by hand, enter the tag, and turn the CurseForge switch on.

The step does nothing on a tag push. If the switch is off, it does not run. If the switch is on and the secret is missing, it stops before any upload. When it runs, it:

- reads `## Interface` from the toc (`16001` becomes `1.60.1`)
- loads `https://wow.curseforge.com/api/game/versions`
- keeps the single row named `1.60.1` whose type id is `88568` (Forever)
- refuses Retail type `517` and refuses game version `12.2.0`
- posts the zip to `https://wow.curseforge.com/api/projects/1859668/upload-file`

CurseForge can still hold a new file for its own review after a successful upload.
