# Test the installer

## Purpose

Check `install.sh` without touching your real Herdr config, offline first and then through a real download.

## Prerequisites

- `sh`, `dash`, `shellcheck`, `jq` (needed for the key merge), `git` (for the pre-theme source fixture), `curl` and `tar`.
- A shell in the repo root.
- For the download test: the script and mod are pushed to GitHub, and the repo is public.

## Steps

1. `bun run shellcheck` (also `sh -n install.sh` and `dash -n install.sh`).
2. `sh scripts/test-installer.sh` runs every offline case below that has a name, each using its own `mktemp -d` folders (config home, `HOME` and fixture sources), never the real config home; `sh scripts/test-installer.sh <case>` runs one. Cases: `fresh` (this checkout as the source: mod, five themes and a manifest whose every line verifies), `uptodate` (a second run changes nothing and says so), `update-mod` (an unedited install from an older source is replaced without `--force`, Herdr's `jsconfig.json` and `gpui-kit.d.ts` in the folder do not count as edits and the old folder is under `backups/`; a file the newer source no longer ships is removed with the old folder, or kept when edited; a symlinked `backups/` keeps the mod on an unforced update), `edited-mod` (an edited or deleted recorded file keeps the mod, names the file and leaves its manifest line; `--force` replaces it after a backup), `unrecorded-mod` (a pre-manifest install that differs, or a symlinked `mods/git-panel`, is kept; one `--force` run records it and the next run is up to date), `adopt` (an install identical to the source gets a manifest and nothing else changes), `themes` (an unedited theme is updated with a backup, an edited or unrecorded one is kept with its manifest line untouched, `--force` replaces it), `no-hash` (a `PATH` without `sha256sum`, `shasum` and `openssl`: one explaining line, no manifest, an existing mod refused without `--force`, an existing theme kept), `symlink-manifest` (a symlink, dangling link or folder at the manifest path is left alone and nothing is written through it), `interrupted` (a failed theme publish never reaches the manifest and the next run finishes; a run cut off after the swap before the manifest was written is adopted, not kept as edited) and `legacy` (the `keys.json`, `git-graph`, theme-safety, missing-home and `-h` cases below).
3. By hand against a throwaway home with a local checkout as the source: `H=$(mktemp -d) && HERDR_APP_HOME=${H:?} HERDR_MODS_SRC=$PWD sh install.sh` (the `${H:?}` stops the run if `mktemp` failed, so it can never fall back to your real config home). Cover each case in a fresh home:
   - no `keys.json`: mod installed, `keys.json` not created;
   - `keys.json` with a free key: merged, a timestamped backup next to it, other keys preserved;
   - `ctrl-shift-g` already bound: left alone;
   - a second run without `--force`: says the mod and each theme are up to date, nothing changed (with no sha256 tool it is refused instead); after editing `$H/mods/git-panel/main.js`, a run from a newer source keeps the mod and names `main.js`, and with `--force` the old copy is under `$H/backups/`;
   - a symlinked `keys.json`, or one holding two JSON documents: untouched, manual line printed;
   - an old `mods/git-graph` folder: moved to `$H/backups/git-graph-<timestamp>`, `mods/` holds only `git-panel`; with `--no-keys` it is moved and `keys.json` is untouched;
   - a `keys.json` that binds `mod.open:git-graph` (on `ctrl-shift-g` or another key): the value becomes `mod.open:git-panel`, other keys are preserved, a `.bak-<timestamp>` exists, and `ctrl-shift-g` is not added a second time; with a symlink, two JSON documents or no `jq`: untouched and a note says what to change;
   - `--no-keys`, a missing `$H`, and a `$H` containing spaces.
   - a fresh home: each of the five `themes/*.json` files (`catppuccin-mocha`, `tokyo-night`, `github-dark-default`, `one-dark-pro`, `dracula`) exists in `$H/themes/` and matches `themes/` byte for byte (`for f in themes/*.json; do cmp "$f" "$H/themes/$(basename "$f")" || echo "DIFF $f"; done`), `NOTICE.md` is not installed, and no `.theme.*` staging folder is left in `$H`;
   - `$H/themes/catppuccin-mocha.json` already holding your own file (nothing recorded for it): kept with one line saying so, while the mod and the other four themes still install; with `--force` the old file is under `$H/backups/` as `catppuccin-mocha.json-<timestamp>-<pid>`, with a counter if that name is taken; a theme the installer installed and you did not edit is replaced on the next run from a newer source without `--force`, with the old file under `$H/backups/`;
   - `$H/themes` as a symlink or a plain file: left alone, one line per theme, nothing written through it; `$H/backups` as a symlink or a plain file: no theme is replaced with `--force`, but an absent theme still installs; test each in its own fresh home;
   - with `--force`, `$H/themes/tokyo-night.json` as a symlink (relative or dangling) or as a directory holding a sentinel file: left alone with a line, `$H/backups` empty;
   - a pre-made `$H/.theme.*` entry (a file or link) never receives or leaks the copy, and no `$H/.theme.*` staging folder from the run is left.
   - `HERDR_MODS_SRC` pointing at a source without `themes/` (a clone of a commit made before the themes, running this installer): the mod installs, each theme is reported as skipped, and `$H/themes` is not created.
   - `HERDR_MODS_SRC` pointing at a source that has only the first two themes (a clone of the commit before the three were added): those two install, the other three are reported as skipped.
4. Real download into a throwaway home: `H=$(mktemp -d) && curl -fsSL https://raw.githubusercontent.com/dhoaibao/herdr-mods/main/install.sh | HERDR_APP_HOME=${H:?} sh`. Pin a commit with `HERDR_MODS_REF=<sha>` (on the `sh` side of the pipe).

## Verify

`"$H/mods/git-panel/mod.json"` exists, no `"$H"/.install-*`, `"$H"/.theme.*`, `"$H"/.keys.json.*` or `"$H"/.herdr-mods.manifest.*` leftovers remain, every line of `"$H/.herdr-mods.manifest"` verifies (`cd "$H" && grep -E '^[0-9a-f]{64}  ' .herdr-mods.manifest | sha256sum -c -`, or `shasum -a 256 -c -`), `herdr-app check "$H/mods/git-panel"` passes, and (when the source has them) each theme in `"$H/themes/"` matches the same file in `themes/`.

## Troubleshooting

- `download failed for ref '<ref>'`: the ref does not exist or the repo is private (raw URLs return 404 for private repos).
- Variables placed before `curl` do not reach `sh`; put them after the pipe.
- `Kept your git-panel mod: ... was edited since it was installed` (or `not installed by this installer`): the install is yours, not an error; `--force` replaces it after a backup.
- An install made before the manifest existed has no record: the first run keeps it, `--force` once records it.
- Never run these tests against your real `~/.config/herdr-app`.
