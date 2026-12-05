# ADR-011: The installer also installs the color themes

- Status: Accepted; the keep rule of the third bullet is superseded by [ADR-012](ADR-012-installer-tracks-ownership-with-manifest.md) (an unedited recorded theme is now updated without `--force`)
- Date: 2026-12-05
- Supersedes: none

## Context

Herdr reads terminal themes from `themes/*.json` in the config home ([herdr.d.ts: `themes()` returns the presets and then `themes/*.json`]). A mod folder is not a place Herdr looks for them: Herdr's sharing guidance for a mod says it holds "only `mods/<name>/` and maybe a `keys.json`", and the gallery copies only `mods/<name>/`. A theme therefore reaches a user either by hand or through this repository's own installer.

The repository first shipped two themes (five since the amendment below), each pinned to a named upstream commit and chosen so that the default foreground stays well above the WCAG AA minimum of 4.5:1 on the background (Catppuccin Mocha 11.3:1, Tokyo Night 10.6:1; the three added later are in the amendment). Some ANSI slots, such as black and bright black, are dimmer than that on the background; the figures describe the default text only.

## Decision

`install.sh` also installs the themes, with the same restraint it applies to a mod and to `keys.json`:

- It installs exactly two file names, `catppuccin-mocha.json` and `tokyo-night.json` (five since the amendment below), from the same source root it already resolves for the mod and `keys.json` (`themes/` at the repo root in a checkout or in the downloaded tarball). `NOTICE.md` in that folder is attribution for the repository and is never installed.
- A source without those files is reported and skipped, and no empty `themes/` folder is created, so an older `HERDR_MODS_REF` or an unrelated local source still installs the mod.
- A destination theme file is the user's once it exists: it is kept, with one line saying so, unless `--force` is given. The mod install still succeeds in that case.
- A theme is copied into a private staging folder that `mktemp -d` creates inside the config home, so the copy never writes through a path someone else prepared, and the staging folder is removed on every exit. It is then published with a hard link, which fails instead of replacing whatever sits at the name, so a file that appeared since the check is never overwritten unbacked; a directory at the name is rejected rather than used as a container.
- With `--force` only a regular file is replaced: the previous file is moved to `<home>/backups/<name>-<timestamp>-<pid>` (with a counter when that name is taken), and a failed publish puts it back without replacing anything. A symlink or directory at the theme name is left alone with a line.
- A symlinked `themes/` (or one that is a file) is never written through, and the theme is skipped with a line. An unsafe `backups/` stops only the forced replacement of an existing theme; an absent theme still installs.
- No theme is selected: the installer never changes the look, never runs `app.theme`, and never touches `settings.json` or `layouts/`.

## Consequences

- Installing gives a user the shipped themes (five since the amendment below) in Settings without further steps; choosing one stays their decision.
- `--force` now replaces theme files too, so the README option table says so.
- The themes carry upstream attribution and licenses in `themes/NOTICE.md`; the Tokyo Night palette file declares MIT while its repository states Apache-2.0, so both notices are kept.
- Herdr's gallery entry for this repository still carries `mods/git-panel/` and the mod's `keys.json` only; the themes arrive through `install.sh` (see [publish a mod](../runbooks/publish-mod.md)).
- The offline installer runbook gains the theme cases (fresh, kept, forced, source without themes, symlinked `themes/`).

## Amendment: five themes

The installed set grows from two file names to five: `catppuccin-mocha.json`, `tokyo-night.json`, `github-dark-default.json`, `one-dark-pro.json` and `dracula.json`. Every other rule above is unchanged: still an exact list of names, never a glob of `themes/`, so a stray file in `themes/` is not installed.

- The three additions are dark themes picked for long reading, each pinned to a named upstream commit with its MIT notice in `themes/NOTICE.md`. Default-foreground contrast on the background is 16.0:1 (GitHub Dark Default), 6.6:1 (One Dark Pro) and 13.4:1 (Dracula); all stay above the 4.5:1 minimum.
- GitHub Dark Default comes from `projekt0n/github-theme-contrib`, the theme author's terminal port, because the VS Code theme repository has no terminal-format file; it can lag Primer's current palette.
- One Dark Pro comes from the `terminal.*` keys of the VS Code theme JSON. Its selection is `#abb2bf30` upstream; Herdr theme files take `#rrggbb` only, so the stored `#41454e` is that color flattened over the background, the one value that is not copied verbatim.
- Herdr already ships an `atom-one-dark` preset close to One Dark Pro; the two can look alike.
- A further theme still needs its own amendment: the list in `install.sh`, the README table, `themes/NOTICE.md` and the installer runbook change together.

## Amendment: themes live at the repo root

Themes are not part of any mod, so they moved from `git-panel/themes/` to a top-level `themes/` folder beside the mod folders. `install.sh` reads `themes/` from the same source root (`$HERDR_MODS_SRC` or the downloaded tarball) instead of `<mod>/themes`; installed behavior is unchanged. A source from before this move has no top-level `themes/`, so its themes are skipped as for any source without them. The repo layout is now: one folder per mod (`<mod>/mods/<mod>/`, `keys.json`, `RECIPE.md`, `preview.png`), plus `themes/`, which is not a mod and is not published to the gallery.
