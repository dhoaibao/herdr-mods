#!/bin/sh
# Install the git-panel mod for the Herdr desktop app.
#
#   curl -fsSL https://raw.githubusercontent.com/dhoaibao/herdr-mods/main/install.sh | sh
#   curl -fsSL https://raw.githubusercontent.com/dhoaibao/herdr-mods/main/install.sh | sh -s -- --force
#
# Options:
#   --force      replace a git-panel mod or theme file that is kept (you edited it, or this
#                installer did not install it); the old copy is moved to <home>/backups/
#   --no-keys    do not touch keys.json
#   -h, --help   show this help
#
# Environment (put it on the sh side of the pipe: `curl ... | HERDR_MODS_REF=<sha> sh`):
#   HERDR_APP_HOME    Herdr config home (default: ~/.config/herdr-app)
#   HERDR_MODS_REF    branch, tag or commit to install (default: main)
#   HERDR_MODS_SRC    path to a local checkout of this repo; skips the download
#
# Apart from a temporary directory, the script only writes inside the Herdr config home. It
# records the sha256 of every file it installs in <home>/.herdr-mods.manifest (outside mods/, so
# Herdr never loads it). On a re-run it replaces the mod and each theme without --force only when
# the installed files are unedited since it put them there; a copy you edited, or one it did not
# install, is kept with a warning, and a copy that is already this version is left alone (and
# recorded, when the manifest does not list it yet). Files Herdr writes into the mod folder are not
# recorded and never count as edits. Without a sha256 tool (sha256sum, shasum or openssl) nothing
# can be told apart: an existing mod is refused and an existing theme kept unless --force is given.
# It never creates keys.json (a file with one key would replace Herdr's default shortcuts), and
# never replaces a key binding you have.
#
# It also installs the five color themes this repo ships (themes/catppuccin-mocha.json,
# tokyo-night.json, github-dark-default.json, one-dark-pro.json and dracula.json) into
# <home>/themes/, under the same rule. No theme is selected for you: pick one in Herdr's Settings.
# The one exception is the rename: an old git-graph mod is moved to <home>/backups/ and a key
# bound to mod.open:git-graph is pointed at git-panel (backup kept next to keys.json).
#
# Everything runs inside main(), called on the last line, so a truncated download runs nothing.

REPO="dhoaibao/herdr-mods"
MOD="git-panel"
MANIFEST_NAME=".herdr-mods.manifest"

usage() {
  cat <<'EOF'
Usage: install.sh [--force] [--no-keys]

  --force      replace a git-panel mod or theme that is kept because you edited it or this
               installer did not install it (old copies move to <home>/backups/)
  --no-keys    do not touch keys.json

An unedited copy this installer installed earlier is updated without --force. Themes: the five
theme files this repo ships are installed into <home>/themes/ under the same rule.

Environment: HERDR_APP_HOME (config home), HERDR_MODS_REF (branch, tag or commit),
HERDR_MODS_SRC (local checkout, skips the download).
EOF
}

say() { printf '%s\n' "$*"; }
die() { printf 'install.sh: %s\n' "$*" >&2; exit 1; }

# Whether a keys file binds the old mod as a value (not just as a key). Without jq: a text search.
has_old_binding() {
  if command -v jq >/dev/null 2>&1 && [ "$(jq -s 'length' "$1" 2>/dev/null)" = "1" ]; then
    jq -e 'any(..; . == "mod.open:git-graph")' "$1" >/dev/null 2>&1
  else
    grep -q '"mod.open:git-graph"' "$1" 2>/dev/null
  fi
}

cleanup() {
  rm -rf "$TMP"
  if [ -n "${STAGE:-}" ]; then rm -rf "$STAGE"; fi
  if [ -n "${KEYS_NEW:-}" ]; then rm -f "$KEYS_NEW"; fi
  if [ -n "${THEME_STAGE:-}" ]; then rm -rf "$THEME_STAGE"; fi
  if [ -n "${MAN_NEW:-}" ]; then rm -f "$MAN_NEW"; fi
}

# The first sha256 tool found. Without one, an existing file cannot be told from the person's edit.
pick_hasher() {
  if command -v sha256sum >/dev/null 2>&1; then HASHER=sha256sum
  elif command -v shasum >/dev/null 2>&1; then HASHER=shasum
  elif command -v openssl >/dev/null 2>&1; then HASHER=openssl
  else HASHER=""
  fi
}

# hash_file FILE: print the sha256 of the file's content, or fail.
hash_file() {
  case "$HASHER" in
    sha256sum) HF_OUT=$(sha256sum 2>/dev/null <"$1" | cut -d' ' -f1) ;;
    shasum) HF_OUT=$(shasum -a 256 2>/dev/null <"$1" | cut -d' ' -f1) ;;
    openssl) HF_OUT=$(openssl dgst -sha256 2>/dev/null <"$1" | sed 's/.*= *//') ;;
    *) return 1 ;;
  esac
  case "$HF_OUT" in
    "" | *[!0-9a-f]*) return 1 ;;
  esac
  [ "${#HF_OUT}" -eq 64 ] || return 1
  printf '%s\n' "$HF_OUT"
}

# The manifest is held in ENTRIES, one "<sha256><two spaces><path relative to the config home>" line per
# file the installer put there (the line shape `sha256sum -c` reads, run from the config home).
entry_get() {
  printf '%s\n' "$ENTRIES" | EP="$1" awk 'BEGIN { p = ENVIRON["EP"] } substr($0, 65, 2) == "  " && substr($0, 67) == p { print substr($0, 1, 64); exit }'
}

entry_set() {
  if [ "$(entry_get "$1")" = "$2" ]; then return 0; fi
  ENTRIES=$(
    printf '%s\n' "$ENTRIES" | EP="$1" awk 'BEGIN { p = ENVIRON["EP"] } !(substr($0, 65, 2) == "  " && substr($0, 67) == p) && length($0) > 0'
    printf '%s  %s\n' "$2" "$1"
  )
  MAN_DIRTY=1
}

entry_drop() {
  if [ -z "$(entry_get "$1")" ]; then return 0; fi
  ENTRIES=$(printf '%s\n' "$ENTRIES" | EP="$1" awk 'BEGIN { p = ENVIRON["EP"] } !(substr($0, 65, 2) == "  " && substr($0, 67) == p) && length($0) > 0')
  MAN_DIRTY=1
}

# entries_with_prefix PREFIX: "<sha256><tab><path>" for each recorded path that starts with PREFIX.
entries_with_prefix() {
  printf '%s\n' "$ENTRIES" | EP="$1" awk 'BEGIN { p = ENVIRON["EP"] } substr($0, 65, 2) == "  " && substr($0, 67, length(p)) == p { print substr($0, 1, 64) "\t" substr($0, 67) }'
}

# Read the manifest, unless there is no hash tool or its path is a link or not a regular file: then
# nothing is read or written and every installed file counts as not recorded.
load_manifest() {
  ENTRIES=""
  MAN_DIRTY=0
  MAN_OK=0
  if [ -z "$HASHER" ]; then
    say "Note: no sha256 tool found (sha256sum, shasum or openssl), so an existing mod or theme is kept unless --force is given and no $MANIFEST_NAME is written."
    return 0
  fi
  if [ -L "$MANIFEST" ] || { [ -e "$MANIFEST" ] && [ ! -f "$MANIFEST" ]; }; then
    say "$MANIFEST is a symlink or not a regular file; left it alone, so installed files count as not recorded."
    return 0
  fi
  MAN_OK=1
  if [ -f "$MANIFEST" ]; then
    ENTRIES=$(grep -E '^[0-9a-f]{64}  .' "$MANIFEST" || true)
  fi
}

# Write ENTRIES: staged inside the config home and moved into place, so the file is always whole. Called
# only after the files it lists are in place, so an interrupted run never claims a file it did not install.
commit_manifest() {
  if [ "$MAN_OK" -ne 1 ] || [ "$MAN_DIRTY" -ne 1 ]; then return 0; fi
  # Checked again just before the move: the path may have changed since it was loaded.
  if [ -L "$MANIFEST" ] || { [ -e "$MANIFEST" ] && [ ! -f "$MANIFEST" ]; }; then
    say "$MANIFEST is a symlink or not a regular file; left it alone."
    MAN_OK=0
    return 0
  fi
  if ! MAN_NEW=$(mktemp "$HOME_DIR/$MANIFEST_NAME.XXXXXX"); then
    MAN_NEW=""
    say "Could not stage $MANIFEST_NAME inside $HOME_DIR; it was not updated."
    MAN_OK=0
    return 0
  fi
  {
    printf '# herdr-mods install manifest: files the installer put in this folder (sha256sum -c format)\n'
    if [ -n "$ENTRIES" ]; then printf '%s\n' "$ENTRIES"; fi
  } >"$MAN_NEW"
  chmod 644 "$MAN_NEW"
  mv -f "$MAN_NEW" "$MANIFEST"
  MAN_NEW=""
  MAN_DIRTY=0
}

# Whether the source (SHIP, "<sha256><tab><path>") ships the file recorded as home-relative path $1.
ship_has() {
  while IFS="$TAB" read -r _ SH_PATH; do
    if [ "mods/$MOD/$SH_PATH" = "$1" ]; then return 0; fi
  done <"$SHIP"
  return 1
}

# Whether the installed mod is this source: every file the source ships is there with the same content, and
# no file this installer recorded earlier but the source no longer ships is still there (a retired file is
# removed with the old folder, so the mod is not "the same" while one remains).
mod_matches_source() {
  [ -s "$SHIP" ] || return 1
  while IFS="$TAB" read -r MM_HASH MM_PATH; do
    MM_FILE="$DEST/$MM_PATH"
    if [ -L "$MM_FILE" ] || [ ! -f "$MM_FILE" ]; then return 1; fi
    MM_NOW=$(hash_file "$MM_FILE") || return 1
    [ "$MM_NOW" = "$MM_HASH" ] || return 1
  done <"$SHIP"
  entries_with_prefix "mods/$MOD/" >"$TMP/recorded-mod"
  while IFS="$TAB" read -r _ MM_REC; do
    if ship_has "$MM_REC"; then continue; fi
    if [ -e "$HOME_DIR/$MM_REC" ] || [ -L "$HOME_DIR/$MM_REC" ]; then return 1; fi
  done <"$TMP/recorded-mod"
  return 0
}

# Whether every file recorded for the mod is still there with the recorded content. Sets MOD_WHY when not.
# Files Herdr writes into the mod folder, and anything else the person adds, are not recorded and not looked at.
mod_unedited() {
  entries_with_prefix "mods/$MOD/" >"$TMP/recorded-mod"
  if [ ! -s "$TMP/recorded-mod" ]; then
    MOD_WHY="it was not installed by this installer (no record in $MANIFEST_NAME)"
    return 1
  fi
  while IFS="$TAB" read -r MU_HASH MU_PATH; do
    MU_FILE="$HOME_DIR/$MU_PATH"
    MU_NAME=${MU_PATH#"mods/$MOD/"}
    if [ -L "$MU_FILE" ]; then MOD_WHY="$MU_NAME is a symlink"; return 1; fi
    if [ ! -f "$MU_FILE" ]; then MOD_WHY="$MU_NAME is missing"; return 1; fi
    MU_NOW=$(hash_file "$MU_FILE") || MU_NOW=""
    if [ "$MU_NOW" != "$MU_HASH" ]; then MOD_WHY="$MU_NAME was edited since it was installed"; return 1; fi
  done <"$TMP/recorded-mod"
  return 0
}

# Decide what to do with an existing mod: skip (it is this source), install (replace it) or keep it.
classify_mod() {
  MOD_ACTION=keep
  MOD_WHY=""
  if [ -L "$DEST" ] || [ ! -d "$DEST" ]; then
    MOD_WHY="$DEST is a symlink or not a folder"
  elif mod_matches_source; then
    MOD_ACTION=skip
  elif mod_unedited; then
    MOD_ACTION=install
    # An update nobody asked to force must not move the old copy through a backups/ that is a link or a
    # file, as a theme replacement already refuses to; --force is the person's explicit choice.
    if [ "$FORCE" -ne 1 ] && { [ -L "$HOME_DIR/backups" ] || { [ -e "$HOME_DIR/backups" ] && [ ! -d "$HOME_DIR/backups" ]; }; }; then
      MOD_ACTION=keep
      MOD_WHY="$HOME_DIR/backups is a symlink or not a folder, so the old copy cannot be moved aside safely"
    fi
  fi
  if [ "$MOD_ACTION" = keep ] && [ "$FORCE" -eq 1 ]; then MOD_ACTION=install; fi
}

# Record the mod's shipped files as installed, and forget recorded files the source no longer ships.
record_mod() {
  entries_with_prefix "mods/$MOD/" >"$TMP/recorded-mod"
  while IFS="$TAB" read -r _ RM_PATH; do
    if ship_has "$RM_PATH"; then continue; fi
    entry_drop "$RM_PATH"
  done <"$TMP/recorded-mod"
  while IFS="$TAB" read -r RM_HASH RM_PATH; do
    entry_set "mods/$MOD/$RM_PATH" "$RM_HASH"
  done <"$SHIP"
}

main() {
  set -eu
  REF="${HERDR_MODS_REF:-main}"
  HOME_DIR="${HERDR_APP_HOME:-$HOME/.config/herdr-app}"
  FORCE=0
  KEYS=1
  STAGE=""
  KEYS_NEW=""
  THEME_STAGE=""
  THEMES_SRC=""
  OLD=""
  ADDED=0
  MIGRATED=0
  MAN_NEW=""
  MAN_OK=0
  MAN_DIRTY=0
  ENTRIES=""
  HASHER=""
  TAB=$(printf '\t')

  for arg in "$@"; do
    case "$arg" in
      --force) FORCE=1 ;;
      --no-keys) KEYS=0 ;;
      -h|--help) usage; return 0 ;;
      *) echo "install.sh: unknown option: $arg" >&2; usage >&2; return 2 ;;
    esac
  done

  TMP=$(mktemp -d)
  trap cleanup EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM

  # 1. Find the mod sources: a local checkout, or the GitHub tarball for REF.
  if [ -n "${HERDR_MODS_SRC:-}" ]; then
    SRC="$HERDR_MODS_SRC/$MOD/mods/$MOD"
    KEYS_SRC="$HERDR_MODS_SRC/$MOD/keys.json"
    THEMES_SRC="$HERDR_MODS_SRC/themes"
  else
    command -v curl >/dev/null 2>&1 || die "curl is required"
    command -v tar >/dev/null 2>&1 || die "tar is required"
    say "Downloading $REPO@$REF ..."
    curl -fsSL "https://github.com/$REPO/archive/$REF.tar.gz" | tar -xz -C "$TMP" || die "download failed for ref '$REF'"
    ROOT=$(find "$TMP" -mindepth 1 -maxdepth 1 -type d | head -n 1)
    [ -n "$ROOT" ] || die "empty archive"
    SRC="$ROOT/$MOD/mods/$MOD"
    KEYS_SRC="$ROOT/$MOD/keys.json"
    THEMES_SRC="$ROOT/themes"
  fi
  [ -f "$SRC/mod.json" ] || die "mod sources not found at $SRC"

  # 2. Install the mod folder: copy to a staging folder beside mods/ first, so a failed or
  #    interrupted copy never leaves a half-installed mod for Herdr to load.
  #
  #    The manifest in the config home records the sha256 of each file this installer put there. An
  #    existing mod is replaced without --force only when it is this source already (nothing to do) or
  #    every recorded file is unedited; otherwise it is the person's and is kept, and --force replaces
  #    it after a backup. Files Herdr writes into the mod folder are not in the manifest and never count.
  [ -d "$HOME_DIR" ] || die "Herdr config home not found: $HOME_DIR (run Herdr once, or set HERDR_APP_HOME)"
  DEST="$HOME_DIR/mods/$MOD"
  MANIFEST="$HOME_DIR/$MANIFEST_NAME"
  SHIP="$TMP/ship"
  pick_hasher
  load_manifest
  : >"$SHIP"
  if [ -n "$HASHER" ]; then
    # The files the source ships: not what Herdr generates (jsconfig.json, *.d.ts, *.error, .DS_Store).
    (cd "$SRC" && find . -type f ! -name jsconfig.json ! -name '*.d.ts' ! -name '*.error' ! -name .DS_Store | LC_ALL=C sort) >"$TMP/ship-paths"
    while IFS= read -r SHIP_PATH; do
      SHIP_PATH=${SHIP_PATH#./}
      SHIP_HASH=$(hash_file "$SRC/$SHIP_PATH") || die "could not hash $SRC/$SHIP_PATH"
      printf '%s\t%s\n' "$SHIP_HASH" "$SHIP_PATH" >>"$SHIP"
    done <"$TMP/ship-paths"
  fi
  MOD_ACTION=install
  MOD_WHY=""
  if [ -e "$DEST" ] || [ -L "$DEST" ]; then
    if [ -z "$HASHER" ]; then
      [ "$FORCE" -eq 1 ] || die "$DEST already exists; re-run with --force to replace it (the old copy is kept)"
    else
      classify_mod
    fi
  fi
  case "$MOD_ACTION" in
    skip)
      if [ "$MAN_OK" -eq 1 ]; then
        record_mod
        if [ "$MAN_DIRTY" -eq 1 ]; then
          commit_manifest
          say "Recorded the installed $MOD (identical to this source) in $MANIFEST"
        else
          say "$MOD is up to date at $DEST"
        fi
      else
        say "$MOD is up to date at $DEST (identical to this source)"
      fi
      ;;
    keep)
      say "Kept your $MOD mod: $MOD_WHY; --force replaces it (the old copy moves to $HOME_DIR/backups/)"
      ;;
    *)
      mkdir -p "$HOME_DIR/mods"
      STAGE="$HOME_DIR/.install-$MOD.$$"
      cp -R "$SRC" "$STAGE"
      if [ -e "$DEST" ] || [ -L "$DEST" ]; then
        # Kept outside mods/ so Herdr does not load the old copy as a second mod.
        mkdir -p "$HOME_DIR/backups"
        OLD="$HOME_DIR/backups/$MOD-$(date +%Y%m%d%H%M%S)-$$"
        mv "$DEST" "$OLD"
        say "Moved the existing mod to $OLD"
      fi
      if ! mv "$STAGE" "$DEST"; then
        # Put the previous install back so the user is not left without the mod.
        if [ -n "$OLD" ] && [ -e "$OLD" ] && [ ! -e "$DEST" ] && [ ! -L "$DEST" ]; then mv "$OLD" "$DEST" && say "Restored the previous install from $OLD"; fi
        die "could not move the new copy into $DEST"
      fi
      say "Installed $MOD to $DEST"
      if [ "$MAN_OK" -eq 1 ]; then
        record_mod
        commit_manifest
      fi
      ;;
  esac

  # This mod was called git-graph before it was renamed. Two copies would answer to the same key, so
  # the old one is moved out of mods/ to backups/ (like --force does, so nothing is lost).
  OLDMOD="$HOME_DIR/mods/git-graph"
  if [ -e "$OLDMOD" ] || [ -L "$OLDMOD" ]; then
    if mkdir -p "$HOME_DIR/backups" \
      && OLDBAK="$HOME_DIR/backups/git-graph-$(date +%Y%m%d%H%M%S)-$$" \
      && mv "$OLDMOD" "$OLDBAK"; then
      say "Moved the old git-graph mod (renamed to $MOD) to $OLDBAK. Open tabs and saved layouts that use --mod git-graph stop working: recreate them with --mod $MOD."
    else
      say "Could not move the old git-graph mod; delete $OLDMOD yourself"
    fi
  fi

  # 3. Add the key binding if it is free; never replace one that is in use. keys.json holds the
  #    whole keymap, so a missing file is not created (it would replace Herdr's defaults).
  if [ "$KEYS" -eq 1 ] && [ -f "$KEYS_SRC" ]; then
    KEYS_DST="$HOME_DIR/keys.json"
    MANUAL="to bind it, add this under \"global\" in $KEYS_DST yourself: $(tr -d '\n' < "$KEYS_SRC")"
    if [ ! -e "$KEYS_DST" ] && [ ! -L "$KEYS_DST" ]; then
      say "No keys.json in $HOME_DIR, so Herdr uses its built-in shortcuts; none was created (a file with one key would replace them). Once you have a keys.json, $MANUAL"
    elif [ -L "$KEYS_DST" ] || [ ! -f "$KEYS_DST" ]; then
      # A symlink (dotfiles managers) would be replaced by a plain file when the merge is moved in.
      if has_old_binding "$KEYS_DST"; then
        say "$KEYS_DST is a symlink or not a regular file; left it alone."
      else
        say "$KEYS_DST is a symlink or not a regular file; left it alone; $MANUAL"
      fi
    elif has_old_binding "$KEYS_DST"; then
      # A binding to the old mod: point it at the renamed one and keep the key the user chose. When this
      # cannot be done (no jq, not a single JSON object), the note after this block says what to change.
      if command -v jq >/dev/null 2>&1 \
        && [ "$(jq -s 'length' "$KEYS_DST" 2>/dev/null)" = "1" ] \
        && KEYS_NEW="$HOME_DIR/.keys.json.$$" \
        && cp "$KEYS_DST" "$KEYS_NEW" \
        && jq '(.. | select(type == "string" and . == "mod.open:git-graph")) |= "mod.open:git-panel"' "$KEYS_DST" > "$KEYS_NEW" 2>/dev/null \
        && [ -s "$KEYS_NEW" ]; then
        BAK="$KEYS_DST.bak-$(date +%Y%m%d%H%M%S)-$$"
        cp "$KEYS_DST" "$BAK"
        mv "$KEYS_NEW" "$KEYS_DST"
        MIGRATED=1
        say "Changed your mod.open:git-graph binding to mod.open:$MOD in $KEYS_DST (backup: $BAK; Herdr no longer auto-updates a keys file you have edited)"
      fi
    elif grep -q 'ctrl-shift-g' "$KEYS_DST"; then
      say "ctrl-shift-g is already bound in $KEYS_DST; left it alone. If that is not git-panel, bind another key: add \"mod.open:git-panel\" under \"global\" in $KEYS_DST yourself."
    elif command -v jq >/dev/null 2>&1 \
      && [ "$(jq -s 'length' "$KEYS_DST" 2>/dev/null)" = "1" ] \
      && KEYS_NEW="$HOME_DIR/.keys.json.$$" \
      && cp "$KEYS_DST" "$KEYS_NEW" \
      && jq -s '.[0] * .[1]' "$KEYS_DST" "$KEYS_SRC" > "$KEYS_NEW" 2>/dev/null \
      && [ -s "$KEYS_NEW" ]; then
      BAK="$KEYS_DST.bak-$(date +%Y%m%d%H%M%S)-$$"
      cp "$KEYS_DST" "$BAK"
      mv "$KEYS_NEW" "$KEYS_DST"
      ADDED=1
      say "Added ctrl-shift-g to $KEYS_DST (backup: $BAK; Herdr no longer auto-updates a keys file you have edited)"
    else
      say "Could not merge keys automatically (jq missing, or keys.json is not a single plain JSON object); $MANUAL"
    fi
  fi

  # A binding to the old mod that was not changed (a symlinked or odd keys.json, no jq, --no-keys) is
  # dead now: say what to change.
  if [ "$MIGRATED" -eq 0 ] && [ -f "$HOME_DIR/keys.json" ] && has_old_binding "$HOME_DIR/keys.json"; then
    say "$HOME_DIR/keys.json still binds mod.open:git-graph, which no longer exists. Replace it with mod.open:$MOD yourself."
  fi

  # 4. Install the themes this repo ships. Herdr reads themes/*.json from the config home, so a
  #    file there is the person's unless the manifest shows this installer put it there and it is
  #    unedited: then it is updated, anything else is kept unless --force is given. Only these
  #    five names are installed, and a source without them is skipped rather than an empty folder
  #    being created.
  THEMES_INSTALLED=0
  for THEME in catppuccin-mocha.json tokyo-night.json github-dark-default.json one-dark-pro.json dracula.json; do
    THEME_SRC="$THEMES_SRC/$THEME"
    THEME_DST="$HOME_DIR/themes/$THEME"
    if [ ! -f "$THEME_SRC" ] || [ -L "$THEME_SRC" ]; then
      say "Skipped theme $THEME: this source does not have it"
      continue
    fi
    # A symlinked themes/ (or one that is a file) is left alone: a theme write must never travel
    # through it, and a dangling link would take the file somewhere the person cannot see.
    if [ -L "$HOME_DIR/themes" ] || { [ -e "$HOME_DIR/themes" ] && [ ! -d "$HOME_DIR/themes" ]; }; then
      say "Skipped theme $THEME: $HOME_DIR/themes is not a plain directory; left it alone"
      continue
    fi
    THEME_H=""
    if [ -n "$HASHER" ]; then
      THEME_H=$(hash_file "$THEME_SRC") || die "could not hash $THEME_SRC"
    fi
    if [ -e "$THEME_DST" ] || [ -L "$THEME_DST" ]; then
      # An existing file is replaced without --force only when it is unedited since this installer put it
      # there (its hash is the recorded one); one that is already this source is only recorded.
      REPLACE=$FORCE
      THEME_WHY=""
      if [ -n "$HASHER" ] && [ -f "$THEME_DST" ] && [ ! -L "$THEME_DST" ]; then
        THEME_NOW=$(hash_file "$THEME_DST") || THEME_NOW=""
        THEME_REC=""
        if [ "$MAN_OK" -eq 1 ]; then THEME_REC=$(entry_get "themes/$THEME"); fi
        if [ "$THEME_NOW" = "$THEME_H" ]; then
          if [ "$MAN_OK" -eq 1 ] && [ "$THEME_REC" != "$THEME_H" ]; then
            entry_set "themes/$THEME" "$THEME_H"
            commit_manifest
            say "Recorded the installed theme $THEME (identical to this source)"
          else
            say "Theme $THEME is up to date"
          fi
          continue
        elif [ -n "$THEME_REC" ] && [ "$THEME_NOW" = "$THEME_REC" ]; then
          REPLACE=1
        elif [ -n "$THEME_REC" ]; then
          THEME_WHY="edited since it was installed"
        else
          THEME_WHY="not installed by this installer"
        fi
      fi
      if [ "$REPLACE" -ne 1 ]; then
        say "Kept your theme $THEME (${THEME_WHY:+$THEME_WHY; }--force replaces it and moves the old file to backups/)"
        continue
      fi
      # Only a regular file is backed up and replaced: a link would turn dangling once moved into
      # backups/, and a directory is not a theme file. Anything else is the person's to sort out.
      if [ -L "$THEME_DST" ] || [ ! -f "$THEME_DST" ]; then
        say "Kept your theme $THEME: $THEME_DST is not a regular file, so nothing was replaced"
        continue
      fi
      if [ -L "$HOME_DIR/backups" ] || { [ -e "$HOME_DIR/backups" ] && [ ! -d "$HOME_DIR/backups" ]; }; then
        say "Kept your theme $THEME: $HOME_DIR/backups is not a plain directory, so nothing was replaced"
        continue
      fi
      if ! mkdir -p "$HOME_DIR/backups"; then
        say "Kept your theme $THEME: could not create $HOME_DIR/backups"
        continue
      fi
      # Timestamped like the mod backups, with a counter so two runs in the same second never
      # overwrite each other's backup.
      THEME_OLD="$HOME_DIR/backups/$THEME-$(date +%Y%m%d%H%M%S)-$$"
      THEME_N=1
      while [ -e "$THEME_OLD" ] || [ -L "$THEME_OLD" ]; do
        THEME_OLD="$HOME_DIR/backups/$THEME-$(date +%Y%m%d%H%M%S)-$$-$THEME_N"
        THEME_N=$((THEME_N + 1))
      done
    else
      THEME_OLD=""
      if ! mkdir -p "$HOME_DIR/themes"; then
        say "Skipped theme $THEME: could not create $HOME_DIR/themes"
        continue
      fi
    fi
    # Staged in a private directory made exclusively inside the config home (mktemp -d), so the copy
    # never writes through a path someone else prepared and the destination only ever receives a
    # whole file. THEME_STAGE stays set until the directory is gone; cleanup removes it on any exit.
    if ! THEME_STAGE=$(mktemp -d "$HOME_DIR/.theme.XXXXXX"); then
      THEME_STAGE=""
      say "Skipped theme $THEME: could not create a staging folder inside $HOME_DIR"
      continue
    fi
    if ! cp "$THEME_SRC" "$THEME_STAGE/$THEME" || [ ! -s "$THEME_STAGE/$THEME" ]; then
      rm -rf "$THEME_STAGE"
      THEME_STAGE=""
      say "Skipped theme $THEME: could not stage it inside $HOME_DIR"
      continue
    fi
    if [ -n "$THEME_OLD" ] && ! mv "$THEME_DST" "$THEME_OLD"; then
      rm -rf "$THEME_STAGE"
      THEME_STAGE=""
      say "Kept your theme $THEME: could not move it to $HOME_DIR/backups/"
      continue
    fi
    # Published with a hard link, which fails instead of replacing whatever now sits at the name
    # (a file or link that appeared since the check above), so nothing is overwritten unbacked.
    # A directory at the name is rejected first: ln would put the file inside it.
    if [ ! -d "$THEME_DST" ] && ln "$THEME_STAGE/$THEME" "$THEME_DST" 2>/dev/null; then
      rm -rf "$THEME_STAGE"
      THEME_STAGE=""
      THEMES_INSTALLED=$((THEMES_INSTALLED + 1))
      say "Installed theme $THEME to $THEME_DST"
      # Recorded only now, and only when the installed file is the source's, so the manifest never
      # lists a theme that is not in place.
      if [ "$MAN_OK" -eq 1 ] && [ "$(hash_file "$THEME_DST" || true)" = "$THEME_H" ]; then
        entry_set "themes/$THEME" "$THEME_H"
        commit_manifest
      fi
    else
      rm -rf "$THEME_STAGE"
      THEME_STAGE=""
      # The old file was already moved aside: put it back, again without replacing anything.
      if [ -n "$THEME_OLD" ]; then
        if ln "$THEME_OLD" "$THEME_DST" 2>/dev/null; then
          rm -f "$THEME_OLD"
          die "could not install theme $THEME; your previous file is back in place"
        fi
        die "could not install theme $THEME; your previous file is kept at $THEME_OLD"
      fi
      die "could not install theme $THEME: $THEME_DST appeared or could not be written; left it alone"
    fi
  done

  say ""
  say "Done. Herdr hot-reloads mods."
  if [ "$ADDED" -eq 1 ]; then say "Press ctrl-shift-g to open git-panel."; fi
  if [ "$MIGRATED" -eq 1 ]; then say "The key you had bound to git-graph now opens git-panel."; fi
  if [ "$THEMES_INSTALLED" -gt 0 ]; then
    say "Themes are in $HOME_DIR/themes. Pick one in Settings; none was selected for you."
  fi
  say "The Pull requests tab needs the GitHub CLI: https://cli.github.com (gh auth login)."
}

main "$@"
