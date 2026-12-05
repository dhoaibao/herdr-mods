# ADR-012: The installer tracks what it installed with a manifest

- Status: Accepted
- Date: 2026-12-05
- Supersedes: the replacement rule of [ADR-004](ADR-004-installer-never-creates-keys-json.md) (an existing install is refused unless `--force`) and the keep rule of [ADR-011](ADR-011-installer-ships-themes.md) (an existing theme file is kept unless `--force`). Every other rule of both stands.

## Context

`install.sh` could not tell a file it had installed from one the person had edited, so it only had two answers for an existing mod or theme: refuse (or keep), or replace everything with `--force`. Updating to a newer version therefore always needed `--force`, even when nothing had been touched, and `--force` also discarded edits whenever there were any (only after a backup). The installer is a `curl | sh` script for a user-owned config home, so the safe default for an unknown file has to stay "keep it".

Two details of the real mod folder shape the design. Herdr writes git-ignored generated files into it (`jsconfig.json`, `gpui-kit.d.ts`; see [sync the live copy](../runbooks/sync-live-copy.md)), and a local checkout used as the source can contain them too, so a hash of the whole folder would change every time Herdr rewrites them and would make every install look edited. And Herdr loads every folder under `mods/`, so a record kept inside it would be loaded or replaced with the mod.

## Decision

`install.sh` keeps a manifest, `<home>/.herdr-mods.manifest`, and decides from it:

- Format: one `# ...` header line, then one `<sha256><two spaces><path relative to the home>` line per file the installer put there (`mods/git-panel/<file>`, `themes/<name>.json`). It is the line shape `sha256sum -c` reads, run from the home, so a person can verify it by hand. It sits at the home root, outside `mods/` and `themes/`, so Herdr never loads it. The hash is `sha256sum`, else `shasum -a 256`, else `openssl dgst -sha256`.
- The mod's recorded set is the files the source ships under `git-panel/mods/git-panel`, minus the names Herdr generates (`jsconfig.json`, `*.d.ts`, `*.error`, `.DS_Store`, the Herdr-written entries `.gitignore` lists for a mod folder). Only recorded files are compared; Herdr's generated files and anything the person adds are neither recorded nor counted as edits.
- Mod, in this order: if every file the source ships is in the installed mod with the same content, nothing is replaced (the install is recorded if the manifest does not list it yet, otherwise it is "up to date"); else if every recorded file exists unedited, the mod is replaced without `--force` through the same staging, backup and swap as before (the old folder, extras included, goes to `<home>/backups/`); else it is kept with a warning that names the reason (edited, missing, not recorded, or a symlink or non-folder) and `--force` replaces it after a backup as before. The first check comes first so a run cut off after the swap but before the manifest was written finishes on the next run instead of looking edited. A file the installer recorded earlier that the source no longer ships counts against "the same" while it is still installed, so the unedited-replace path removes it with the old folder (it is kept, like any edit, when the person changed it). An update that was not forced also keeps the mod when `<home>/backups` is a symlink or not a folder, as a theme replacement does, instead of moving the old copy through it; `--force` is the person's explicit choice and proceeds as before.
- Themes follow the same rule per file, through the unchanged staging, backup and hard-link publish: identical is recorded or up to date, unedited since recorded is replaced with a backup, edited or unrecorded is kept with a warning, `--force` replaces it. Every safety rule of ADR-011 (regular files only, no writes through a symlink, unsafe `themes/` or `backups/`, no theme selected) is unchanged.
- The manifest is written by staging a `mktemp` file inside the home and moving it into place, after the mod step and after each theme is published, and a theme or mod entry is added only once the file is in place. A kept file keeps its old entry, a file with no entry gets none, and lines for other paths are carried over. A manifest path that is a symlink or not a regular file is neither read nor written, with one line saying so, and every installed file then counts as not recorded.
- Without a hash tool, nothing can be told apart: the installer prints one line, writes no manifest, and keeps the previous behavior (an existing mod is refused and an existing theme kept unless `--force`).
- A kept mod does not stop the run (exit 0), so keys and themes are still handled. `--force` on a mod or theme that is already this version changes nothing.

## Consequences

- Updating needs no `--force` while the installed files are unedited; `--force` is only for a kept copy.
- An install made before the manifest has no record, so the first run keeps it (unless its files already match the source, which are recorded); one `--force` run records it. Historical release hashes were rejected to avoid a list that grows with every release.
- A person who deleted or edited a recorded file keeps it until `--force`; files the person added to the mod folder never block an update, but an update moves the whole old folder, those files included, to `<home>/backups/`.
- `keys.json` handling is unchanged, so a re-run that is otherwise up to date can still add `ctrl-shift-g` to a `keys.json` that lacks it, after the usual backup.
- A local-checkout source still copies Herdr's generated files with `cp -R`; the manifest does not record them, and [sync the live copy](../runbooks/sync-live-copy.md) already says never to copy them. Fixing the copy is separate work.
- The installer tests are now a script, `scripts/test-installer.sh`, run offline in throwaway folders (see [test the installer](../runbooks/test-installer.md)).
- Rejected: a hash of the whole mod folder (Herdr's generated files break it, and it cannot say which file was edited); a manifest inside `mods/` or the mod folder (Herdr loads it or it is replaced with the mod, and themes would have nowhere to be recorded); a JSON manifest read with `jq` (`jq` is optional for the installer); mtime or size (not content, and `cp` resets mtimes); a state folder outside the home (the installer writes only inside the home); keeping the `--force`-only model (the problem).
