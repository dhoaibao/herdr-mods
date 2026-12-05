# herdr-mods

A collection of mods for the [Herdr](https://herdr.dev) desktop app. Each mod lives in its own folder and follows Herdr's sharing layout, so it can be installed by copying `mods/<name>/` into your Herdr config home.

| Mod | Description | Default key |
| --- | --- | --- |
| [git-panel](git-panel/) | Commit graph, branches, tags and stashes, everyday git operations, a GitHub pull-request browser and a git config view | `ctrl-shift-g` |

## git-panel

A repository overlay with four tabs. (It was called `git-graph` until it grew past the graph. [`install.sh`](install.sh) moves an old `git-graph` install to `<home>/backups/` and points a `keys.json` binding at `mod.open:git-panel`; saved tabs or layouts that use `--mod git-graph` you change yourself. Without the installer: delete `~/.config/herdr-app/mods/git-graph/` and change `mod.open:git-graph` to `mod.open:git-panel` in your `keys.json`.)

**Graph**
- Lane-based commit graph with ref chips, author and relative time, rendered in a virtual list.
- Branch menu: filter, switch, track a remote branch, or create a new one.
- Fetch, Pull (`--ff-only`) and Push with ahead/behind indicators. Push asks for a second click and never forces. A branch that never had an upstream is published with `push -u origin HEAD`; one whose upstream was deleted on the remote is not re-published (the mod tells you instead); otherwise it runs a plain `push`.
- Search the loaded commits by subject, author, ref name or hash: non-matches are dimmed, `Enter` and `Shift+Enter` step through the matches.
- Working-tree state: a count of the entries `git status` lists (an untracked folder counts once) and of conflicts beside the branch chip, and a banner while a merge, cherry-pick, revert, rebase or `git am` is in progress.
- Guarded local writes: at a selected commit, create a branch or a tag (annotated with a message) or check it out detached; under Refs > Stashes, stash changes (untracked files included), apply a stash, or pop or drop one (two clicks); under Refs > Branches, rename a branch or delete one (`-d` when it is merged into HEAD and not ahead of its upstream, `-D` otherwise, two clicks, never the current branch); at a commit, cherry-pick or revert it onto the current branch (two clicks, clean tracked files, no merge commits); and abort a merge, rebase, cherry-pick or revert that is in progress (two clicks; it discards the work on it so far). Names are validated and nothing else runs during a merge or rebase. There is no reset, discard, force, `stash clear` or continue/skip. The success note of a delete, pop or drop stays up and shows how to bring the item back. See [ADR-007](docs/decisions/ADR-007-allow-guarded-local-writes.md) and [ADR-010](docs/decisions/ADR-010-allow-force-deleting-local-branches.md).
- Commit details with the full hash (Copy), clickable parents, author and committer, changed files, and per-file diffs with intra-line highlighting. A `History` button on a file's diff lists the commits that touched it up to the open commit (renames followed, at most 100); click one to jump to it in the graph.
- A chip beside the branch chip shows the current branch's pull request (number, state, review decision, CI dot); click it to open that PR. It appears only after you have opened the Pull requests tab in that view, meaning the overlay, tab or pane (until then the Graph tab never contacts GitHub); from then on, for every repository that view follows, it asks GitHub through `gh` about once a minute while the Graph tab is selected and wide, and it stays hidden when there is no PR, no `gh`, or `prChip` is `false`.
- Operation status is reported as plain text, including git's own error messages.

**Refs**
- Lists (read-only): local branches (upstream, `↑n`/`↓n`, `gone`, and `merged` when reachable from HEAD), tags (annotated or not), stashes and the reflog (most recent 100). Click a stash to see its files and diff and to apply, pop or drop it; click a branch to show it in the graph, switch to it, rename or delete it; click a tag or reflog entry to show its commit in the graph.

**Pull requests** (requires [`gh`](https://cli.github.com))
- Open, Merged and Closed lists with CI status, draft state, review decision, branch and author.
- Detail panel with merge state (ready, blocked, behind, conflicts), labels, requested reviewers, checks, reviews, the rendered description and changed files; click a file to see its diff.
- Checkout (`gh pr checkout`), Open in browser, and Hide (dismisses the detail panel only).
- Actions on GitHub, each behind a two-click confirm (the first click turns the button red for 5 s, the second runs it): **Merge** (merge, squash or rebase, only when the PR is open, not a draft and GitHub reports it clean), **Close PR**, **Ready for review** (for a draft) and **Delete branch** (the head branch of a merged PR from this repository, on GitHub only; refused for the default branch, a branch another open PR targets, or one that moved since the merge). Creating and reviewing PRs are intentionally out of scope.

**Config**
- Read-only list of the effective git configuration (`git config --list --show-origin --show-scope`), grouped by section, with the scope (local, global, system, ...) and file each setting comes from.
- Filter by scope (All, Local, Global) and by text. Masking is best effort: credentials in URLs (including `url.<base>.insteadOf` keys) and proxy settings, `http.extraHeader`, and values of settings whose key (section, subsection or name) contains `pass`, `token` or `secret` are hidden; other secrets stored under arbitrary keys are not. Editing configuration is intentionally out of scope.

![git-panel config tab](git-panel/preview-config.png)

### Requirements

- Herdr desktop app (not the TUI)
- `git`
- `gh`, authenticated, for the Pull requests tab and the pull request chip

![git-panel preview](git-panel/preview.png)

### Install

```sh
curl -fsSL https://raw.githubusercontent.com/dhoaibao/herdr-mods/main/install.sh | sh
```

[`install.sh`](install.sh) downloads the repository tarball and copies `git-panel` into your Herdr config home. It records the sha256 of every file it installs in `<home>/.herdr-mods.manifest` (outside `mods/`, so Herdr never loads it), and uses that record to update safely: run it again and a mod or theme you have not edited since it was installed is replaced without `--force` (the old copy moves to `<home>/backups/`), one that is already this version is left alone, and one you edited, or that this installer did not install, is kept with a warning until you pass `--force`. Files Herdr writes into the mod folder (`jsconfig.json`, `*.d.ts`) are not recorded and never count as edits. An install made before the manifest existed has no record, so the first run keeps it (unless its files match this version exactly, which it just records): run it once with `--force`, and later runs update by themselves. Without a sha256 tool (`sha256sum`, `shasum` or `openssl`) it cannot tell your edits apart, so it refuses an existing mod and keeps an existing theme unless you pass `--force`, and it writes no manifest. If it finds the old `git-graph` mod, it moves that to `<home>/backups/` (so Herdr does not load two copies; nothing is deleted) and changes a `keys.json` binding to `mod.open:git-graph` into `mod.open:git-panel`, after a timestamped backup of the file. It also copies the five color themes this repo ships into `<home>/themes/` under the same rule, and no theme is ever selected for you. Apart from a temporary download directory, it writes only inside the config home. Read it before piping it to a shell.

Key binding: `keys.json` holds your whole keymap, so the installer never creates one (a file with a single key would replace Herdr's default shortcuts). If you already have one and `ctrl-shift-g` is free, it adds the binding with `jq` after saving a backup next to the file. Herdr treats any edited `keys.json` as yours and stops adding new default shortcuts to it. If `jq` is missing, the key is taken, there is no file, or the file is a symlink (dotfiles managers), the installer prints the line to add by hand.

| Option / variable | Effect |
| --- | --- |
| `sh -s -- --force` | Replace a mod or theme that is kept because you edited it or the installer did not install it; the old copy moves to `<home>/backups/` |
| `sh -s -- --no-keys` | Leave `keys.json` alone |
| `sh -s -- -h`, `--help` | Print the options and exit without installing |
| `HERDR_MODS_REF=<commit>` | Install a specific branch, tag or commit instead of `main` |
| `HERDR_APP_HOME=<dir>` | Use another Herdr config home (default `~/.config/herdr-app`) |
| `HERDR_MODS_SRC=<dir>` | Install from a local checkout of this repo instead of downloading |

Set variables on the `sh` side of the pipe: `curl -fsSL <url> | HERDR_MODS_REF=<commit> sh`. For a fully pinned install, use the same commit in the `install.sh` URL instead of `main`.

Manual install: copy `git-panel/mods/git-panel` to `~/.config/herdr-app/mods/`, and for the themes copy the `themes/*.json` files (not `NOTICE.md`) to `~/.config/herdr-app/themes/`. If you have a `~/.config/herdr-app/keys.json` (a keys file is yours to merge, never replace), add [`git-panel/keys.json`](git-panel/keys.json) to it:

```json
{ "global": { "ctrl-shift-g": "mod.open:git-panel" } }
```

Herdr hot-reloads mods, so no restart is needed.

### Themes

The installer copies these five themes into `<home>/themes/`, where Herdr offers them in Settings:

| Theme | Background | Foreground | Contrast | Upstream |
| --- | --- | --- | --- | --- |
| `catppuccin-mocha` | `#1e1e2e` | `#cdd6f4` | 11.3:1 | [`catppuccin/alacritty`](https://github.com/catppuccin/alacritty) |
| `tokyo-night` | `#1a1b26` | `#c0caf5` | 10.6:1 | [`folke/tokyonight.nvim`](https://github.com/folke/tokyonight.nvim) |
| `github-dark-default` | `#0d1117` | `#e6edf3` | 16.0:1 | [`projekt0n/github-theme-contrib`](https://github.com/projekt0n/github-theme-contrib) |
| `one-dark-pro` | `#282c34` | `#abb2bf` | 6.6:1 | [`Binaryify/OneDark-Pro`](https://github.com/Binaryify/OneDark-Pro) |
| `dracula` | `#282a36` | `#f8f8f2` | 13.4:1 | [`dracula/alacritty`](https://github.com/dracula/alacritty) |

All are dark, and the default foreground of each is well above the WCAG AA minimum of 4.5:1 on its background (some ANSI slots, such as black and bright black, are dimmer). `one-dark-pro` has the lowest contrast of the five, and its selection is the upstream color flattened to `#rrggbb` because Herdr theme files take no alpha (see `themes/NOTICE.md`). Nothing is selected for you: pick one in Settings, or keep the theme you have. A theme file you have not edited since the installer put it there is updated on a re-run; one you edited, or one of the same name that the installer did not install, is kept unless you pass `--force`. Upstream attribution and licenses are in [`themes/NOTICE.md`](themes/NOTICE.md).

### Usage

Press `ctrl-shift-g`, or pick `Git panel` in the command palette, to open the overlay on the current folder. To open it as a tab with specific options:

```sh
herdr-app do tab.new --mod git-panel --props '{"folder":"/path/to/repo","tab":"prs","state":"open"}'
```

| Prop | Values | Meaning |
| --- | --- | --- |
| `folder` | path | Repository to show |
| `tab` | `graph`, `refs`, `prs`, `config` | Initial tab |
| `scope` | `all`, `local`, `global` | Initial scope filter of the Config tab |
| `state` | `open`, `merged`, `closed` | Initial pull-request filter |
| `pr` | number | Pull request to open in the detail panel |
| `prChip` | `false` | Never show the current-branch pull request chip on the Graph tab, even after the Pull requests tab was used (the chip is otherwise shown once that tab has been opened, and then asks GitHub through `gh` about once a minute) |

## Security

Herdr mods are unsandboxed JavaScript with the same access as the app. `git-panel` runs these commands in the repository you open it on:

- `git`: `fetch --all --prune` (contacts remotes and removes stale remote-tracking refs), `pull --ff-only`, `push`, `switch` (including `--track`, `-c` and `--detach`), `branch <name> <hash>`, `tag` (lightweight, or `-a -m` with a message), `stash push --include-untracked`, `stash apply <hash>`, `stash pop stash@{n}`, `stash drop stash@{n}`, `branch -m`, `branch -d` and `branch -D`, `cherry-pick <hash>`, `revert --no-edit <hash>`, `merge`/`rebase`/`cherry-pick`/`revert` with `--abort`, and read-only queries (`log` (including `--decorate=full` for the graph, and `--follow` for a file's history), `show`, `status --porcelain=v2`, `for-each-ref` (including `--merged HEAD`), `stash list`, `reflog`, `rev-list`, `rev-parse` (including `--git-path`, to detect a merge, rebase, cherry-pick, revert or patch in progress, including before an Abort, and `--verify` before a stash pop, drop or branch delete), `check-ref-format` (before a branch is renamed, or a tag or a branch from a commit is created; a branch created from the menu is validated by the name filter and by `switch -c` itself), `status --porcelain --untracked-files=no` and `merge-base --is-ancestor <hash> HEAD` (before a cherry-pick or revert, and before a merged branch that is ahead of its upstream is deleted with `-D`), `symbolic-ref`, `config --get`, `config --list --show-origin --show-scope -z` for the Config tab).
- `gh`: `pr list`, `pr view` (with a number for the detail panel; without one, about once a minute while the Graph tab is selected and wide, and only after the Pull requests tab was opened in that view, for the current branch's chip), `pr diff` (read-only, contact GitHub), `pr checkout` (may fetch from a fork and add a remote) and `pr view --web` (opens your browser). Writes to GitHub, two clicks each, after `pr view <n> --repo <host>/<owner>/<repo> --json state,isDraft,mergeable,mergeStateStatus,headRefOid,baseRefName` is read again and still matches (for a merge, the base branch too) (the repository always comes from the PR's own URL, passed as `--repo`): `pr merge <n> --repo <host>/<owner>/<repo> --merge|--squash|--rebase --match-head-commit <oid>`, `pr close <n> --repo <host>/<owner>/<repo>`, `pr ready <n> --repo <host>/<owner>/<repo>`, and for Delete branch the reads `repo view <host>/<owner>/<repo> --json defaultBranchRef`, `pr list --repo <host>/<owner>/<repo> --base <branch> --state open --limit 1 --json number`, `pr list --repo <host>/<owner>/<repo> --head <branch> --state open --limit 100 --json number,isCrossRepository` (refuses when another open pull request of the repository has the branch as its head) and `api --hostname <host> repos/<owner>/<repo>/git/ref/heads/<branch>` followed by `api --hostname <host> -X DELETE repos/<owner>/<repo>/git/refs/heads/<branch>` (remote branch only).

It never creates or reviews pull requests, never merges with admin rights or auto-merge, never deletes a local branch through `gh`, never forces a push, and never runs `reset`, `clean`, `restore`, a `rebase` or `merge` of its own or `stash clear`. Review the source before installing.

## Development

The running app loads `~/.config/herdr-app/mods/<name>/`; this repository holds the source of truth for sharing. Mirror changes between the two.

```sh
bun install                                       # dev tooling only (mods have no dependencies); also installs the git pre-commit hook
herdr-app check git-panel/mods/git-panel          # renders the initial state; also writes the .d.ts files
bun run check                                     # eslint, prettier --check, shellcheck, tsc
bun run format                                    # apply Prettier
sh scripts/test-installer.sh                      # offline installer tests, in throwaway folders
```

`bun run typecheck` reads the type declarations Herdr writes into the mod folder (`gpui-kit.d.ts`, git-ignored; it declares `gpui-kit`, `gpui-base` and `herdr`), so run `herdr-app check` once first. The pre-commit hook (Husky, `.husky/pre-commit`) runs the same checks and skips `typecheck` or `shellcheck` with a warning when their prerequisite is missing; `bun run check` itself fails in that case. The hook checks the working tree, not only what is staged. Bypass it with `git commit --no-verify` or `HUSKY=0`; a git client that cannot find `bun` (exit 127) needs bun on its PATH, for example via `~/.config/husky/init.sh`. The mods run in Herdr's own runtime, so ESLint assumes no Node or browser globals.

`herdr-app check` does not exercise click handlers or later UI states, so test those in the app. See [`git-panel/RECIPE.md`](git-panel/RECIPE.md) for the build brief and known gpui-kit limitations, and [`AGENTS.md`](AGENTS.md) for contributor and agent guidance.
