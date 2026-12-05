<!-- b-init-managed:start -->
# Agent Instructions

## Repository Purpose

Source repo for Herdr desktop-app mods, one folder per mod, laid out like a Herdr config home (`<mod>/mods/<mod>/`, optional `keys.json`, `RECIPE.md`, `preview.png`); color themes are not part of a mod and live in the top-level `themes/`. Currently ships `git-panel`. Origin: `dhoaibao/herdr-mods`.

## Project Operating Guide

### Architecture and change map

- `git-panel/mods/git-panel/main.js`: the `View` class (state, refresh, tabs) that forwards to the feature modules, which are functions taking the view as `v` (ADR-008): `render.js` (layout), `ops.js` (the one write path `op()`, the two-click confirm, fetch/pull/push), `writes.js` (guarded commit writes), `detail.js`/`diff.js` (commit panel and diffs), `graph.js`/`log.js` (rows, lanes, log parsing), `menu.js` (branch menu), `search.js`, `ui.js` (widgets), `shared.js` (constants), `refs.js`, `config.js`, `status.js`, `history.js`. `prs.js`: Pull requests tab (uses `gh`). `prwrites.js`: the guarded GitHub writes (merge, close, ready for review, delete head branch) and their action bar (ADR-009). `mod.json`: overlay size/placement and the command-palette entry. `*.svg`: button icons. A new feature goes in its own module, not into `main.js`.
- `git-panel/keys.json`: keys the mod expects; users merge it into `~/.config/herdr-app/keys.json`.
- `git-panel/RECIPE.md`: brief to rebuild the mod. Update it when behavior or gotchas change.
- `README.md`: mod table, trust note, install steps.
- `install.sh`: curl-installable POSIX installer (tarball download, adds `ctrl-shift-g` to an existing `keys.json` only when free and never creates one, moves an old `git-graph` mod to `<home>/backups/` and points a `mod.open:git-graph` binding at `git-panel` (ADR-004), since a one-key file would replace Herdr's default shortcuts). It records the sha256 of every file it installs in `<home>/.herdr-mods.manifest` (outside `mods/`, written by staging and `mv`, never through a symlink) and replaces the mod and each theme without `--force` only when the installed files are unedited since then (Herdr-generated `jsconfig.json`, `*.d.ts`, `*.error` and `.DS_Store` are not recorded and never count); a file already at this version is left alone (and recorded), one that is edited or unrecorded is kept with a warning until `--force` moves it to `<home>/backups/` first (ADR-012). Without a sha256 tool it falls back to refusing an existing mod and keeping an existing theme unless `--force`. It also installs the themes in `themes/` into `<home>/themes/`: only those five file names, a source without them is skipped, `--force` replaces a kept theme file (a regular file only), a symlink, directory or unsafe `themes/`/`backups/` is left alone, publishing never overwrites an entry that appeared meanwhile, and no theme is selected for the user (ADR-011). Keep the README install table in step with its options and variables.
- `themes/` (repo root, a sibling of the mod folders, not part of any mod): the five theme files the installer copies into the config home's `themes/` folder (`catppuccin-mocha.json`, `tokyo-night.json`, `github-dark-default.json`, `one-dark-pro.json`, `dracula.json`, pinned to named upstream commits) and `NOTICE.md` with their attribution, which is never installed (ADR-011).
- `git-panel/preview.png` (Graph tab) and `git-panel/preview-config.png` (Config tab, opened with `"scope":"local"` so `~/.gitconfig` stays out): cropped `herdr-app shot` of the mod on a throwaway demo repo; never include the Herdr sidebar or real workspace names.

### Canonical sources and generated files

- The repo copy is a snapshot. The running app loads `~/.config/herdr-app/mods/<mod>/` and hot-reloads it; Herdr writes `jsconfig.json` and `gpui-kit.d.ts` there (git-ignored; `gpui-kit.d.ts` also declares the `herdr` module, and `herdr.d.ts` itself sits at the config-home root). Keep the two copies in sync by hand; do not edit the live copy without mirroring the change here.
- gpui-kit and herdr APIs: `~/.config/herdr-app/{AGENTS.md,herdr.d.ts,gpui-kit.d.ts}`.

### Constraints

- Mods are unsandboxed JS that run `git` and `gh`. The mod never forces a push and never creates or reviews PRs on GitHub; its only GitHub writes are the two-click merge, close, ready-for-review and delete-head-branch of ADR-009 (never `--admin`, auto-merge or `gh`'s branch-delete flag), and beyond fetch, pull, push, branch switching and `gh pr checkout` its local writes are limited to the set in ADR-007, with `branch -D` as ADR-010 allows (the PR detail's "Hide" only dismisses the local panel); keep it that way unless the user asks. Keep the Security section of `README.md` in step with every `git`/`gh` subcommand the code runs.
- gpui-kit limits (no handlers in `v_virtual_list` renderers, no `occlude`, reuse of `cx`) are listed in `git-panel/RECIPE.md`.
- Preview with `herdr-app shot <file.png>` on a temporary tab (`herdr-app do tab.new --mod <name> --props '{...}'`, then `tab.close`); do not alter the user's layout or keys.

### Documentation

See [docs/README.md](docs/README.md) for where docs go and how to name them.

## Verification

- `bun install` (also activates the Husky pre-commit hook, `.husky/pre-commit`, which runs the same checks and skips `typecheck`/`shellcheck` with a warning when `gpui-kit.d.ts`/`shellcheck` are missing), then `bun run check` (ESLint, Prettier check, shellcheck, `tsc` type check; it fails when a prerequisite is missing). The hook checks the working tree, not only the index; bypass with `--no-verify` or `HUSKY=0`. Scripts: `lint`, `typecheck`, `format`, `format:check`, `shellcheck`. Dev tooling only; mods have no dependencies, and `package.json`/`bun.lock` are not part of an install.
- `typecheck` needs the git-ignored `gpui-kit.d.ts` Herdr writes into the mod folder (it declares `gpui-kit`, `gpui-base` and `herdr`): run `herdr-app check git-panel/mods/git-panel` first on a machine with Herdr (they are absent on a fresh clone and in CI).
- `herdr-app check git-panel/mods/git-panel` (renders the initial state only).
- `shellcheck install.sh scripts/test-installer.sh` (also in `bun run check`); test the installer offline with `sh scripts/test-installer.sh [case]` (fresh, uptodate, update-mod, edited-mod, unrecorded-mod, adopt, themes, no-hash, symlink-manifest, interrupted, legacy; each case uses `mktemp -d` folders and never the real config home). Run any other case by hand with a throwaway `HERDR_APP_HOME` and `HERDR_MODS_SRC=$PWD`. The cases and the real-download check are in [test the installer](docs/runbooks/test-installer.md).
- Gap: no automated tests; handlers and later UI states need manual use in the app.
<!-- b-init-managed:end -->

## Project Rules
