#!/bin/sh
# Offline tests for install.sh. Every case runs against folders made with mktemp -d: the config
# home (HERDR_APP_HOME), HOME and the fixture sources never point at your real Herdr config, and
# nothing is downloaded.
#
#   sh scripts/test-installer.sh            run every case
#   sh scripts/test-installer.sh <case>     run one case
#
# Cases: fresh uptodate update-mod edited-mod unrecorded-mod adopt themes no-hash
#        symlink-manifest interrupted legacy
#
# Needs sh, cmp, find, sort, jq (key merge cases) and git (the fresh case lists tracked files).

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd) || exit 2
INSTALLER="$ROOT/install.sh"
[ -f "$INSTALLER" ] || { echo "test-installer.sh: $INSTALLER not found" >&2; exit 2; }
SH=$(command -v sh)
WORK=$(mktemp -d) || exit 2
trap 'rm -rf "$WORK"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

unset HERDR_APP_HOME HERDR_MODS_REF HERDR_MODS_SRC
mkdir -p "$WORK/fakehome"
OUT="$WORK/out.txt"
MANIFEST_NAME=".herdr-mods.manifest"
THEMES="catppuccin-mocha tokyo-night github-dark-default one-dark-pro dracula"
RUNPATH=$PATH
CASE=""
CASE_FAILS=0
FAILS=0
RC=0

# ---- helpers ---------------------------------------------------------------------------------

newdir() { mktemp -d "$WORK/d.XXXXXX"; }

# th: sha256 of stdin, whatever tool this machine has.
th() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum | cut -d' ' -f1
  else
    shasum -a 256 | cut -d' ' -f1
  fi
}

# mksrc DIR VERSION: a fixture source laid out like this repo, with content that depends on VERSION.
mksrc() {
  mkdir -p "$1/git-panel/mods/git-panel" "$1/themes" || return 1
  printf '{"name":"git-panel","v":"%s"}\n' "$2" >"$1/git-panel/mods/git-panel/mod.json"
  printf 'main %s\n' "$2" >"$1/git-panel/mods/git-panel/main.js"
  printf 'icon %s\n' "$2" >"$1/git-panel/mods/git-panel/up.svg"
  printf '{ "global": { "ctrl-shift-g": "mod.open:git-panel" } }\n' >"$1/git-panel/keys.json"
  for t in $THEMES; do
    printf '{"theme":"%s","v":"%s"}\n' "$t" "$2" >"$1/themes/$t.json"
  done
}

# run HOME SRC [args...]: run the installer; output goes to $OUT, the exit status to $RC.
run() {
  RH=$1
  RS=$2
  shift 2
  RC=0
  env PATH="$RUNPATH" HERDR_APP_HOME="$RH" HERDR_MODS_SRC="$RS" HOME="$WORK/fakehome" \
    "$SH" "$INSTALLER" "$@" >"$OUT" 2>&1 || RC=$?
}

show_out() { sed 's/^/    | /' "$OUT"; }

# check DESCRIPTION command...: a failed command is reported and counted.
check() {
  desc=$1
  shift
  if "$@"; then
    return 0
  fi
  CASE_FAILS=$((CASE_FAILS + 1))
  printf 'FAIL [%s] %s\n' "$CASE" "$desc"
  show_out
}

# tree_sum DIR: name and hash of every file or link under DIR, for before/after comparisons.
tree_sum() {
  (
    cd "$1" || exit 1
    find . \( -type f -o -type l \) | LC_ALL=C sort | while IFS= read -r f; do
      if [ -L "$f" ]; then
        printf 'link %s -> %s\n' "$f" "$(readlink "$f")"
      else
        printf '%s %s\n' "$(th <"$f")" "$f"
      fi
    done
  )
}

manifest_file() { printf '%s/%s' "$1" "$MANIFEST_NAME"; }

# entry_hash HOME RELPATH: the hash the manifest records for RELPATH (empty when none).
entry_hash() {
  sed -n "s|^\([0-9a-f]\{64\}\)  $2\$|\1|p" "$(manifest_file "$1")" 2>/dev/null
}

has_entry() { [ -n "$(entry_hash "$1" "$2")" ]; }

no_entry() { [ -z "$(entry_hash "$1" "$2")" ]; }

# manifest_verify HOME: the manifest has lines and every line's file exists with that hash.
manifest_verify() {
  mf=$(manifest_file "$1")
  [ -f "$mf" ] && [ ! -L "$mf" ] || return 1
  grep -qE '^[0-9a-f]{64}  ' "$mf" || return 1
  (
    cd "$1" || exit 1
    grep -E '^[0-9a-f]{64}  ' "$mf" | while IFS= read -r line; do
      want=${line%%  *}
      path=${line#*  }
      [ -f "$path" ] && [ ! -L "$path" ] && [ "$(th <"$path")" = "$want" ] || exit 1
    done
  )
}

no_leftovers() {
  for p in "$1"/.install-* "$1"/.theme.* "$1"/.keys.json.* "$1"/.herdr-mods.manifest.*; do
    if [ -e "$p" ] || [ -L "$p" ]; then
      return 1
    fi
  done
  return 0
}

backup_matches() { # backup_matches HOME GLOB: some entry under backups/ matches
  for p in "$1"/backups/$2; do
    [ -e "$p" ] || [ -L "$p" ] && return 0
  done
  return 1
}

jqq() { jq -e "$@" >/dev/null; }

no_backup() { ! backup_matches "$1" "$2"; }

same_theme() { cmp -s "$1/themes/$3.json" "$2/themes/$3.json"; }

# ---- cases -----------------------------------------------------------------------------------

case_fresh() {
  H=$(newdir)
  run "$H" "$ROOT"
  check "exit 0" test "$RC" -eq 0
  check "mod installed" test -f "$H/mods/git-panel/mod.json"
  for t in $THEMES; do
    check "theme $t matches the repo" cmp -s "$ROOT/themes/$t.json" "$H/themes/$t.json"
  done
  check "manifest exists" test -f "$(manifest_file "$H")"
  check "manifest lines verify" manifest_verify "$H"
  check "manifest is not inside mods/" test ! -e "$H/mods/$MANIFEST_NAME"
  if command -v git >/dev/null 2>&1 && git -C "$ROOT" rev-parse --git-dir >/dev/null 2>&1; then
    git -C "$ROOT" ls-files git-panel/mods/git-panel | while IFS= read -r f; do
      rel=${f#git-panel/mods/git-panel/}
      has_entry "$H" "mods/git-panel/$rel" || echo "missing entry: $rel"
    done >"$WORK/missing.txt"
    check "every tracked mod file has a manifest line" test ! -s "$WORK/missing.txt"
    sed 's/^/    missing: /' "$WORK/missing.txt"
  fi
  for t in $THEMES; do
    check "theme $t has a manifest line" has_entry "$H" "themes/$t.json"
  done
  check "no Herdr-generated file is recorded" test -z "$(grep -E '  mods/git-panel/(jsconfig\.json|.*\.d\.ts|.*\.error|\.DS_Store)$' "$(manifest_file "$H")")"
  check "no staging leftovers" no_leftovers "$H"
  check "keys.json not created" test ! -e "$H/keys.json"
  check "mods/ holds only git-panel" test "$(ls "$H/mods")" = "git-panel"
}

case_uptodate() {
  H=$(newdir)
  S=$(newdir)
  mksrc "$S" v1
  run "$H" "$S"
  check "first run exit 0" test "$RC" -eq 0
  tree_sum "$H" >"$WORK/before.txt"
  run "$H" "$S"
  check "second run exit 0" test "$RC" -eq 0
  check "says the mod is up to date" grep -q "git-panel is up to date" "$OUT"
  check "says a theme is up to date" grep -q "dracula.json is up to date" "$OUT"
  check "no backups/" test ! -e "$H/backups"
  tree_sum "$H" >"$WORK/after.txt"
  check "nothing changed" cmp -s "$WORK/before.txt" "$WORK/after.txt"
  run "$H" "$S" --force
  check "--force on an up-to-date install exit 0" test "$RC" -eq 0
  check "--force on an up-to-date install changes nothing" test ! -e "$H/backups"
}

case_update_mod() {
  H=$(newdir)
  S1=$(newdir)
  S2=$(newdir)
  mksrc "$S1" v1
  mksrc "$S2" v2
  run "$H" "$S1"
  check "install from the old source" test "$RC" -eq 0
  # What Herdr writes into a live mod folder; they are not edits.
  printf 'generated\n' >"$H/mods/git-panel/jsconfig.json"
  printf 'declare\n' >"$H/mods/git-panel/gpui-kit.d.ts"
  run "$H" "$S2"
  check "update exit 0 without --force" test "$RC" -eq 0
  check "main.js is the new version" grep -q "main v2" "$H/mods/git-panel/main.js"
  check "old folder is under backups/" backup_matches "$H" "git-panel-*/main.js"
  check "backup keeps the generated extras" backup_matches "$H" "git-panel-*/gpui-kit.d.ts"
  check "manifest verifies" manifest_verify "$H"
  check "manifest holds the new main.js hash" test "$(entry_hash "$H" mods/git-panel/main.js)" = "$(th <"$S2/git-panel/mods/git-panel/main.js")"
  check "unedited themes updated too" same_theme "$S2" "$H" dracula
  check "no staging leftovers" no_leftovers "$H"

  # A file the newer source no longer ships goes with the old folder, even when nothing else changed.
  S3=$(newdir)
  S4=$(newdir)
  mksrc "$S3" v1
  printf 'extra\n' >"$S3/git-panel/mods/git-panel/extra.js"
  mksrc "$S4" v1
  H2=$(newdir)
  run "$H2" "$S3"
  check "retired file: install with the extra file" test -f "$H2/mods/git-panel/extra.js"
  run "$H2" "$S4"
  check "retired file: exit 0" test "$RC" -eq 0
  check "retired file: removed from the mod" test ! -e "$H2/mods/git-panel/extra.js"
  check "retired file: kept in the backup" backup_matches "$H2" "git-panel-*/extra.js"
  check "retired file: no manifest line" no_entry "$H2" mods/git-panel/extra.js
  check "retired file: manifest verifies" manifest_verify "$H2"
  # ... but an edited one is the person's: the mod is kept and --force replaces it.
  H3=$(newdir)
  run "$H3" "$S3"
  printf '// mine\n' >>"$H3/mods/git-panel/extra.js"
  run "$H3" "$S4"
  check "edited retired file: exit 0" test "$RC" -eq 0
  check "edited retired file: kept" grep -q "mine" "$H3/mods/git-panel/extra.js"
  check "edited retired file: warning names it" grep -q "extra.js" "$OUT"
  run "$H3" "$S4" --force
  check "edited retired file --force: removed" test ! -e "$H3/mods/git-panel/extra.js"

  # An unforced update never moves the old mod through a backups/ that is a link; --force is explicit.
  H4=$(newdir)
  run "$H4" "$S1"
  mkdir "$WORK/real-backups2"
  ln -s "$WORK/real-backups2" "$H4/backups"
  run "$H4" "$S2"
  check "symlinked backups/: exit 0" test "$RC" -eq 0
  check "symlinked backups/: mod kept" grep -q "main v1" "$H4/mods/git-panel/main.js"
  check "symlinked backups/: warning names backups" grep -q "backups is a symlink" "$OUT"
  check "symlinked backups/: nothing written through it" test -z "$(ls -A "$WORK/real-backups2")"
}

case_edited_mod() {
  H=$(newdir)
  S1=$(newdir)
  S2=$(newdir)
  mksrc "$S1" v1
  mksrc "$S2" v2
  run "$H" "$S1"
  old=$(entry_hash "$H" mods/git-panel/main.js)
  printf '// my edit\n' >>"$H/mods/git-panel/main.js"
  run "$H" "$S2"
  check "kept run exits 0" test "$RC" -eq 0
  check "edit survives" grep -q "my edit" "$H/mods/git-panel/main.js"
  check "warning names the file" grep -q "main.js" "$OUT"
  check "warning says the mod was kept" grep -q "Kept your git-panel mod" "$OUT"
  check "manifest line unchanged" test "$(entry_hash "$H" mods/git-panel/main.js)" = "$old"
  check "themes still processed" same_theme "$S2" "$H" dracula
  check "no backup of the kept mod" no_backup "$H" "git-panel-*"
  run "$H" "$S2" --force
  check "--force exit 0" test "$RC" -eq 0
  check "--force replaced the mod" grep -q "main v2" "$H/mods/git-panel/main.js"
  check "backup holds the edit" backup_matches "$H" "git-panel-*/main.js"
  check "manifest verifies after --force" manifest_verify "$H"
  check "manifest holds the new hash" test "$(entry_hash "$H" mods/git-panel/main.js)" = "$(th <"$S2/git-panel/mods/git-panel/main.js")"

  # A deleted recorded file counts as an edit.
  H2=$(newdir)
  run "$H2" "$S1"
  rm "$H2/mods/git-panel/main.js"
  run "$H2" "$S2"
  check "missing file: exit 0" test "$RC" -eq 0
  check "missing file: mod kept" test ! -e "$H2/mods/git-panel/main.js"
  check "missing file: warning names it" grep -q "main.js" "$OUT"
  check "missing file: manifest line unchanged" has_entry "$H2" mods/git-panel/main.js
}

case_unrecorded_mod() {
  H=$(newdir)
  S1=$(newdir)
  S2=$(newdir)
  mksrc "$S1" v1
  mksrc "$S2" v2
  mkdir -p "$H/mods"
  cp -R "$S1/git-panel/mods/git-panel" "$H/mods/git-panel"
  run "$H" "$S2"
  check "pre-manifest mod: exit 0" test "$RC" -eq 0
  check "pre-manifest mod kept" grep -q "main v1" "$H/mods/git-panel/main.js"
  check "warning says it is not recorded" grep -q "not installed by this installer" "$OUT"
  check "no mod entry written for it" no_entry "$H" mods/git-panel/main.js
  run "$H" "$S2" --force
  check "--force exit 0" test "$RC" -eq 0
  check "--force replaced it" grep -q "main v2" "$H/mods/git-panel/main.js"
  check "--force left a backup" backup_matches "$H" "git-panel-*/main.js"
  check "--force recorded it" manifest_verify "$H"
  run "$H" "$S2"
  check "next run exits 0" test "$RC" -eq 0
  check "next run says up to date" grep -q "git-panel is up to date" "$OUT"

  # A mods/git-panel that is a link is kept, and --force moves the link, never its target.
  H2=$(newdir)
  mkdir -p "$H2/mods" "$WORK/linktarget"
  printf 'target\n' >"$WORK/linktarget/main.js"
  ln -s "$WORK/linktarget" "$H2/mods/git-panel"
  run "$H2" "$S2"
  check "link: exit 0" test "$RC" -eq 0
  check "link: still a link" test -L "$H2/mods/git-panel"
  check "link: target untouched" grep -q "target" "$WORK/linktarget/main.js"
  check "link: warning mentions the link" grep -qi "symlink" "$OUT"
  run "$H2" "$S2" --force
  check "link --force: exit 0" test "$RC" -eq 0
  check "link --force: now a real folder" test -d "$H2/mods/git-panel" -a ! -L "$H2/mods/git-panel"
  check "link --force: target untouched" grep -q "target" "$WORK/linktarget/main.js"
}

case_adopt() {
  H=$(newdir)
  S=$(newdir)
  mksrc "$S" v1
  run "$H" "$S"
  rm "$(manifest_file "$H")"
  tree_sum "$H" >"$WORK/before.txt"
  run "$H" "$S"
  check "exit 0" test "$RC" -eq 0
  check "manifest written" manifest_verify "$H"
  check "says it recorded the install" grep -q "Recorded the installed git-panel" "$OUT"
  check "mod entries match" has_entry "$H" mods/git-panel/main.js
  check "theme entries match" has_entry "$H" themes/dracula.json
  check "no backups/" test ! -e "$H/backups"
  tree_sum "$H" | grep -v "$MANIFEST_NAME" >"$WORK/after.txt"
  grep -v "$MANIFEST_NAME" "$WORK/before.txt" >"$WORK/before2.txt"
  check "nothing but the manifest changed" cmp -s "$WORK/before2.txt" "$WORK/after.txt"
}

case_themes() {
  H=$(newdir)
  S1=$(newdir)
  S2=$(newdir)
  mksrc "$S1" v1
  mksrc "$S2" v2
  run "$H" "$S1"
  printf '// mine\n' >>"$H/themes/dracula.json"
  dracula_old=$(entry_hash "$H" themes/dracula.json)
  printf '{"own":"tokyo"}\n' >"$H/themes/tokyo-night.json"
  grep -v "themes/tokyo-night.json" "$(manifest_file "$H")" >"$WORK/m.tmp"
  cat "$WORK/m.tmp" >"$(manifest_file "$H")"
  run "$H" "$S2"
  check "update exit 0" test "$RC" -eq 0
  check "unedited theme updated" same_theme "$S2" "$H" catppuccin-mocha
  check "unedited theme backed up" backup_matches "$H" "catppuccin-mocha.json-*"
  check "edited theme kept" grep -q "mine" "$H/themes/dracula.json"
  check "edited theme warned" grep -q "Kept your theme dracula.json" "$OUT"
  check "edited theme keeps its manifest line" test "$(entry_hash "$H" themes/dracula.json)" = "$dracula_old"
  check "unrecorded theme kept" grep -q "own" "$H/themes/tokyo-night.json"
  check "unrecorded theme warned" grep -q "Kept your theme tokyo-night.json" "$OUT"
  check "unrecorded theme gets no manifest line" no_entry "$H" themes/tokyo-night.json
  check "mod updated" grep -q "main v2" "$H/mods/git-panel/main.js"
  run "$H" "$S2" --force
  check "--force exit 0" test "$RC" -eq 0
  check "--force replaced the edited theme" same_theme "$S2" "$H" dracula
  check "--force replaced the unrecorded theme" same_theme "$S2" "$H" tokyo-night
  check "--force backed up the edited theme" backup_matches "$H" "dracula.json-*"
  check "--force backed up the unrecorded theme" backup_matches "$H" "tokyo-night.json-*"
  check "manifest verifies" manifest_verify "$H"
  run "$H" "$S2"
  check "next run exits 0" test "$RC" -eq 0
  check "next run: every theme up to date" test "$(grep -c "json is up to date" "$OUT")" -eq 5
}

# A PATH holding only the tools install.sh needs, so that no sha256 tool can be found.
nohash_path() {
  d="$WORK/nohash-bin"
  mkdir -p "$d"
  for tool in sh cp mv rm mkdir mktemp find sed cut awk grep tr date ln chmod cat head jq wc sort dirname basename env mkdir rmdir readlink; do
    p=$(command -v "$tool" 2>/dev/null) || continue
    [ -x "$p" ] && ln -sf "$p" "$d/$tool"
  done
  printf '%s' "$d"
}

case_no_hash() {
  S1=$(newdir)
  S2=$(newdir)
  mksrc "$S1" v1
  mksrc "$S2" v2
  RUNPATH=$(nohash_path)
  H=$(newdir)
  run "$H" "$S1"
  check "fresh install exit 0" test "$RC" -eq 0
  check "one line explains the missing tool" test "$(grep -c "no sha256 tool" "$OUT")" -eq 1
  check "mod installed" test -f "$H/mods/git-panel/mod.json"
  check "themes installed" same_theme "$S1" "$H" dracula
  check "no manifest written" test ! -e "$(manifest_file "$H")"
  run "$H" "$S2"
  check "second run refused as before" test "$RC" -eq 1
  check "refusal names --force" grep -q -- "--force" "$OUT"
  check "refused run changed nothing" grep -q "main v1" "$H/mods/git-panel/main.js"
  run "$H" "$S2" --force
  check "--force exit 0" test "$RC" -eq 0
  check "--force replaced the mod" grep -q "main v2" "$H/mods/git-panel/main.js"
  check "--force left a backup" backup_matches "$H" "git-panel-*/main.js"
  check "still no manifest" test ! -e "$(manifest_file "$H")"
  H2=$(newdir)
  mkdir -p "$H2/themes"
  printf '{"own":"dracula"}\n' >"$H2/themes/dracula.json"
  run "$H2" "$S1"
  check "existing theme: exit 0" test "$RC" -eq 0
  check "existing theme kept" grep -q "own" "$H2/themes/dracula.json"
  check "existing theme warned" grep -q "Kept your theme dracula.json" "$OUT"
  RUNPATH=$PATH
}

case_symlink_manifest() {
  S1=$(newdir)
  S2=$(newdir)
  mksrc "$S1" v1
  mksrc "$S2" v2
  # A link to a file outside the home.
  H=$(newdir)
  printf 'SENTINEL\n' >"$WORK/outside.txt"
  ln -s "$WORK/outside.txt" "$(manifest_file "$H")"
  run "$H" "$S1"
  check "link: exit 0" test "$RC" -eq 0
  check "link: still a link" test -L "$(manifest_file "$H")"
  check "link: target unchanged" test "$(cat "$WORK/outside.txt")" = "SENTINEL"
  check "link: one line says it was left alone" grep -q "$MANIFEST_NAME.*left it alone" "$OUT"
  check "link: mod installed" test -f "$H/mods/git-panel/mod.json"
  check "link: themes installed" same_theme "$S1" "$H" dracula
  run "$H" "$S1"
  check "link, identical install: exit 0" test "$RC" -eq 0
  run "$H" "$S2"
  check "link, different source: exit 0" test "$RC" -eq 0
  check "link, different source: mod kept as unrecorded" grep -q "main v1" "$H/mods/git-panel/main.js"
  check "link: target still unchanged" test "$(cat "$WORK/outside.txt")" = "SENTINEL"
  # A dangling link: nothing is created through it.
  H2=$(newdir)
  ln -s "$WORK/never-created.txt" "$(manifest_file "$H2")"
  run "$H2" "$S1"
  check "dangling: exit 0" test "$RC" -eq 0
  check "dangling: target not created" test ! -e "$WORK/never-created.txt"
  check "dangling: still a link" test -L "$(manifest_file "$H2")"
  # A folder.
  H3=$(newdir)
  mkdir "$(manifest_file "$H3")"
  run "$H3" "$S1"
  check "folder: exit 0" test "$RC" -eq 0
  check "folder: still empty" test -z "$(ls -A "$(manifest_file "$H3")")"
  check "folder: mod installed" test -f "$H3/mods/git-panel/mod.json"
  check "no staging leftovers" no_leftovers "$H"
}

case_interrupted() {
  S1=$(newdir)
  S2=$(newdir)
  mksrc "$S1" v1
  mksrc "$S2" v2
  # A theme publish that fails: ln is how a theme is published.
  shim="$WORK/ln-shim"
  mkdir -p "$shim"
  printf '#!/bin/sh\nexit 1\n' >"$shim/ln"
  chmod +x "$shim/ln"
  H=$(newdir)
  RUNPATH="$shim:$PATH"
  run "$H" "$S1"
  RUNPATH=$PATH
  check "failed publish exits non-zero" test "$RC" -ne 0
  check "failure is reported" grep -q "could not install theme" "$OUT"
  check "mod was installed and recorded" manifest_verify "$H"
  check "mod entry present" has_entry "$H" mods/git-panel/main.js
  check "no theme entry for an uninstalled theme" test -z "$(grep '  themes/' "$(manifest_file "$H")")"
  check "no theme file" test ! -e "$H/themes/catppuccin-mocha.json"
  check "no staging leftovers" no_leftovers "$H"
  run "$H" "$S1"
  check "re-run exit 0" test "$RC" -eq 0
  check "re-run keeps the recorded mod" grep -q "git-panel is up to date" "$OUT"
  check "re-run installs the themes" same_theme "$S1" "$H" dracula
  check "re-run records the themes" has_entry "$H" themes/dracula.json
  check "re-run manifest verifies" manifest_verify "$H"
  check "re-run made no backups" test ! -e "$H/backups"

  # Cut off after the swap but before the manifest was written: the files are the new source,
  # the manifest still holds the old hashes.
  H2=$(newdir)
  run "$H2" "$S1"
  cp "$S2/git-panel/mods/git-panel/"* "$H2/mods/git-panel/"
  run "$H2" "$S2"
  check "after-swap run: exit 0" test "$RC" -eq 0
  check "after-swap run: mod adopted, not kept" test "$(grep -c "Kept your git-panel mod" "$OUT")" -eq 0
  check "after-swap run: no mod backup" no_backup "$H2" "git-panel-*"
  check "after-swap run: manifest verifies" manifest_verify "$H2"
  check "after-swap run: new main.js hash" test "$(entry_hash "$H2" mods/git-panel/main.js)" = "$(th <"$S2/git-panel/mods/git-panel/main.js")"
  check "after-swap run: no staging leftovers" no_leftovers "$H2"
}

case_legacy() {
  S=$(newdir)
  mksrc "$S" v1
  KEYS_MERGED='{"global":{"ctrl-shift-j":"x"},"other":1}'

  H=$(newdir)
  run "$H" "$S"
  check "no keys.json: exit 0" test "$RC" -eq 0
  check "no keys.json: mod installed" test -f "$H/mods/git-panel/mod.json"
  check "no keys.json: not created" test ! -e "$H/keys.json"
  for t in $THEMES; do
    check "theme $t installed" same_theme "$S" "$H" "$t"
  done
  check "NOTICE.md is not installed" test ! -e "$H/themes/NOTICE.md"
  check "no staging leftovers" no_leftovers "$H"

  H=$(newdir)
  printf '%s\n' "$KEYS_MERGED" >"$H/keys.json"
  run "$H" "$S"
  check "free key: exit 0" test "$RC" -eq 0
  check "free key: merged" jqq '.global["ctrl-shift-g"] == "mod.open:git-panel" and .global["ctrl-shift-j"] == "x" and .other == 1' "$H/keys.json"
  check "free key: backup next to it" test -n "$(ls "$H"/keys.json.bak-* 2>/dev/null)"
  check "free key: no staging leftovers" no_leftovers "$H"

  H=$(newdir)
  printf '{"global":{"ctrl-shift-g":"other.cmd"}}\n' >"$H/keys.json"
  cp "$H/keys.json" "$WORK/keys.before"
  run "$H" "$S"
  check "bound key: left alone" cmp -s "$WORK/keys.before" "$H/keys.json"
  check "bound key: no backup" test -z "$(ls "$H"/keys.json.bak-* 2>/dev/null)"

  H=$(newdir)
  printf '{"global":{}}\n' >"$WORK/keys-real.json"
  ln -s "$WORK/keys-real.json" "$H/keys.json"
  run "$H" "$S"
  check "symlinked keys.json: still a link" test -L "$H/keys.json"
  check "symlinked keys.json: target untouched" test "$(cat "$WORK/keys-real.json")" = '{"global":{}}'
  check "symlinked keys.json: manual line printed" grep -q "yourself" "$OUT"

  H=$(newdir)
  printf '{"a":1}\n{"b":2}\n' >"$H/keys.json"
  cp "$H/keys.json" "$WORK/keys.before"
  run "$H" "$S"
  check "two documents: untouched" cmp -s "$WORK/keys.before" "$H/keys.json"

  H=$(newdir)
  mkdir -p "$H/mods/git-graph"
  printf 'old\n' >"$H/mods/git-graph/mod.json"
  printf '%s\n' "$KEYS_MERGED" >"$H/keys.json"
  cp "$H/keys.json" "$WORK/keys.before"
  run "$H" "$S" --no-keys
  check "git-graph, --no-keys: exit 0" test "$RC" -eq 0
  check "git-graph: moved to backups/" backup_matches "$H" "git-graph-*"
  check "git-graph: mods/ holds only git-panel" test "$(ls "$H/mods")" = "git-panel"
  check "--no-keys: keys.json untouched" cmp -s "$WORK/keys.before" "$H/keys.json"

  H=$(newdir)
  printf '{"global":{"ctrl-alt-p":"mod.open:git-graph"},"keep":true}\n' >"$H/keys.json"
  run "$H" "$S"
  check "old binding: exit 0" test "$RC" -eq 0
  check "old binding: now git-panel" jqq '.global["ctrl-alt-p"] == "mod.open:git-panel" and .keep == true' "$H/keys.json"
  check "old binding: ctrl-shift-g not added" jqq '.global | has("ctrl-shift-g") | not' "$H/keys.json"
  check "old binding: backup exists" test -n "$(ls "$H"/keys.json.bak-* 2>/dev/null)"

  RC=0
  env HERDR_APP_HOME="$WORK/nope" HERDR_MODS_SRC="$S" HOME="$WORK/fakehome" "$SH" "$INSTALLER" >"$OUT" 2>&1 || RC=$?
  check "missing home: exit 1" test "$RC" -eq 1
  check "missing home: says so" grep -q "Herdr config home not found" "$OUT"
  check "missing home: not created" test ! -e "$WORK/nope"

  H=$(newdir)/"a b"
  mkdir -p "$H"
  run "$H" "$S"
  check "home with spaces: exit 0" test "$RC" -eq 0
  check "home with spaces: mod installed" test -f "$H/mods/git-panel/mod.json"

  H=$(newdir)
  mkdir "$WORK/real-themes"
  ln -s "$WORK/real-themes" "$H/themes"
  run "$H" "$S"
  check "symlinked themes/: exit 0" test "$RC" -eq 0
  check "symlinked themes/: nothing written through it" test -z "$(ls -A "$WORK/real-themes")"
  check "symlinked themes/: one line per theme" test "$(grep -c "Skipped theme" "$OUT")" -eq 5
  check "symlinked themes/: mod installed" test -f "$H/mods/git-panel/mod.json"

  H=$(newdir)
  mkdir "$WORK/real-backups" "$H/themes"
  ln -s "$WORK/real-backups" "$H/backups"
  printf '{"own":"dracula"}\n' >"$H/themes/dracula.json"
  run "$H" "$S" --force
  check "symlinked backups/: exit 0" test "$RC" -eq 0
  check "symlinked backups/: existing theme not replaced" grep -q "own" "$H/themes/dracula.json"
  check "symlinked backups/: nothing written through it" test -z "$(ls -A "$WORK/real-backups")"
  check "symlinked backups/: absent theme still installed" same_theme "$S" "$H" catppuccin-mocha

  H=$(newdir)
  mkdir "$H/themes"
  printf '{"own":"catppuccin"}\n' >"$H/themes/catppuccin-mocha.json"
  run "$H" "$S"
  check "own theme: exit 0" test "$RC" -eq 0
  check "own theme: kept" grep -q "own" "$H/themes/catppuccin-mocha.json"
  check "own theme: said so" grep -q "Kept your theme catppuccin-mocha" "$OUT"
  check "own theme: other themes installed" same_theme "$S" "$H" dracula
  run "$H" "$S" --force
  check "own theme --force: exit 0" test "$RC" -eq 0
  check "own theme --force: replaced" same_theme "$S" "$H" catppuccin-mocha
  check "own theme --force: backed up" backup_matches "$H" "catppuccin-mocha.json-*"

  H=$(newdir)
  mkdir "$H/themes"
  ln -s "$WORK/dangling.json" "$H/themes/tokyo-night.json"
  run "$H" "$S" --force
  check "dangling theme link: exit 0" test "$RC" -eq 0
  check "dangling theme link: still a link" test -L "$H/themes/tokyo-night.json"
  check "dangling theme link: nothing created through it" test ! -e "$WORK/dangling.json"
  check "dangling theme link: backups/ empty" test -z "$(ls -A "$H/backups" 2>/dev/null)"

  H=$(newdir)
  NOTHEMES=$(newdir)
  mksrc "$NOTHEMES" v1
  rm -rf "$NOTHEMES/themes"
  run "$H" "$NOTHEMES"
  check "source without themes: exit 0" test "$RC" -eq 0
  check "source without themes: mod installed" test -f "$H/mods/git-panel/mod.json"
  check "source without themes: reported" test "$(grep -c "Skipped theme" "$OUT")" -eq 5
  check "source without themes: themes/ not created" test ! -e "$H/themes"

  H=$(newdir)
  run "$H" "$S" --bogus
  check "unknown option: exit 2" test "$RC" -eq 2
  run "$H" "$S" -h
  check "-h: exit 0" test "$RC" -eq 0
  check "-h: usage printed" grep -q "Usage:" "$OUT"
  check "-h: installed nothing" test ! -e "$H/mods"
}

# ---- runner ----------------------------------------------------------------------------------

ALL="fresh uptodate update-mod edited-mod unrecorded-mod adopt themes no-hash symlink-manifest interrupted legacy"

run_case() {
  CASE=$1
  CASE_FAILS=0
  case " $ALL " in
    *" $CASE "*) ;;
    *)
      echo "test-installer.sh: unknown case '$CASE' (cases: $ALL)" >&2
      exit 2
      ;;
  esac
  fn="case_$(printf '%s' "$CASE" | tr - _)"
  "$fn"
  if [ "$CASE_FAILS" -eq 0 ]; then
    echo "ok   $CASE"
  else
    echo "FAIL $CASE ($CASE_FAILS failed checks)"
    FAILS=$((FAILS + 1))
  fi
}

if [ "$#" -eq 0 ]; then
  # shellcheck disable=SC2086 # ALL is a list of case names to split
  set -- $ALL
fi
for c in "$@"; do
  run_case "$c"
done
[ "$FAILS" -eq 0 ]
