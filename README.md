# Questmeister (source repo)

Quest optimizer addon for WoW Forever. The addon itself lives in the `Questmeister/` folder.

## Local-first workflow

The local copy on Ed-Desktop at `C:\Users\ed_dr\src\Questmeister` is canonical. GitHub is only a mirror of it.

1. Edit locally, in `C:\Users\ed_dr\src\Questmeister`.
2. Commit locally.
3. Run `git fetch`, then `git status -sb` and `git rev-list --left-right --count origin/<branch>...HEAD` to confirm local and remote are in sync.
4. Push after every change. Never force-push.
5. Never edit on GitHub directly.
6. The live AddOns install is copied from this local repo, never the other way around.

See BRANCHES.md for the current branch layout.
