#!/usr/bin/env bash
set -uo pipefail

# dotfiles — unified manager for the ~/dotfiles repository.
#
# The repository's .config/ is the source of truth: files are symlinked into
# ~/.config (and ~/.zshrc). Generated/theme-owned and user-owned files are
# deliberately left alone. Heavy lifting is delegated to install.sh / update.sh
# where it already exists; everything else is native here.

REPO="${DOTFILES_REPO:-$HOME/dotfiles}"
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles"
ACTIVE_FILE="$STATE_DIR/active-set"
if [[ -n "${DOTFILES_SET:-}" ]]; then
    SET_NAME="$DOTFILES_SET"
elif [[ -r "$ACTIVE_FILE" ]]; then
    SET_NAME="$(tr -d '\r\n' < "$ACTIVE_FILE")"
else
    SET_NAME="43pr"
fi
SRC="$REPO/$SET_NAME"
CONFIG_DIR="$HOME/.config"
BACKUP_ROOT="$HOME/.config-backups"
TIMESTAMP="$(date '+%Y-%m-%d_%H-%M-%S')"
BACKUP_DIR="$BACKUP_ROOT/$TIMESTAMP"

# Written by theme.py at runtime: copied once, then owned by the theme.
GENERATED_FILES=(
    "kitty/matugen.conf"
    "hypr/hyprlock-colors.conf"
    "gtk-3.0/colors.css"
    "gtk-4.0/colors.css"
    "gtk-3.0/settings.ini"
    "gtk-4.0/settings.ini"
    "rofi/colors.rasi"
    "quickshell/Theme.qml"
)

# Kept as real files in ~/.config (globs, relative to ~/.config).
USER_OWNED=(
    "quickshell/state/*"
    "fastfetch/*"
    "cava/*"
    "rofi/config.rasi"
    "43pr/themes/*"
    "btop/btop.conf"
    "neofetch/*"
    "nwg-look/*"
    "xed/*"
    "spicetify/config-xpui.ini"
    "starship.toml"
    "hypr/monitors.lua"
)

# The repo also ships the older rice's files. The live desktop shell owns the
# versions in ~/.config, so never link, diff or flag these by default.
DO_NOT_LINK=(
    "hypr/hyprland.lua"
    "hypr/hyprland-gui.lua"
    "hypr/look.lua"
    "hypr/rules.lua"
    "hypr/keybinds.lua"
    "hypr/hyprlock.conf"
    "hypr/scripts/*"
    "quickshell/shell.qml"
    "gtk-3.0/gtk.css"
    "gtk-4.0/gtk.css"
    "kitty/kitty.conf"
    ".dotfiles*"
    ".gitignore"
    "*.pyc"
    "__pycache__/*"
    "applications/*"
    "assets/*"
    "docs/*"
    "icons/*"
    "tests/*"
    "website/*"
    "nix/*"
    "packaging/*"
    ".github/*"
    "install/*"
    "install"
    "sddm/*"
    "serpantinum/settings.json"
    "compositors/mango/*"
    "compositors/niri/*"
    "compositors/sway/*"
    "compositors/umbriel/*"
    "*.md"
    "flake.*"
    "default.nix"
    "version.txt"
    "FUNDING.yml"
    "README.md"
    "LICENSE"
    "NOTICE"
)

if [[ -t 1 ]]; then
    C_RED=$'\033[31m'; C_GREEN=$'\033[32m'; C_YELLOW=$'\033[33m'
    C_BLUE=$'\033[34m'; C_DIM=$'\033[2m'; C_OFF=$'\033[0m'
else
    C_RED=''; C_GREEN=''; C_YELLOW=''; C_BLUE=''; C_DIM=''; C_OFF=''
fi

info()    { printf '%s\n' "$*"; }
ok()      { printf '%s✓%s %s\n' "$C_GREEN" "$C_OFF" "$*"; }
warn()    { printf '%s!%s %s\n' "$C_YELLOW" "$C_OFF" "$*" >&2; }
bad()     { printf '%sx%s %s\n' "$C_RED" "$C_OFF" "$*" >&2; }
die()     { bad "$*"; exit 1; }

usage() {
    cat <<EOF
dotfiles — manage ~/dotfiles (set: $SET_NAME)

Usage: dotfiles <command> [options]

Commands:
  sets                List dotfile set names (active / dormant)
  status              Show link state of every managed file
  list [--all]        List repo files (--all includes user-owned/generated)
  diff [file]         Diff repo files against deployed ones
  link [--dry-run] [--force]
                      Flatten any .config/ into the set folder, then link files
  clone <url> [name] [--activate]
                      Clone a dotfile repo and put all its config in one folder
  get <url> [path] [--force]
                      Download a dotfile into the set folder and link it
  normalize [name]    Flatten .config/ / config/ into a set folder manually
  activate <set>      Switch active set (removes old links, starts new shell)
  deactivate          Stop the active shell and remove its links; keep files
  adopt [path...] [--force]
                      With no args, list unmanaged dotfiles in ~/.config;
                      otherwise adopt each path into the active set (nothing deleted)
  add <file> [--force]
                      Move a real config into the set folder and symlink it back
  unlink <file>       Replace a symlink with a real, independent file
  remove <file>       Remove a managed file (link + set copy, backed up)
  remove <name>       Remove a dormant set by name (backed up)
  remove --set <name> [--yes]
                      Remove a dormant set and all of its links (backed up)
  backup              Archive locally-modified managed files
  update [--packages] Git pull (autostash) + link; --packages also runs install.sh
  install [args...]   Run the full install.sh (packages, links, theme)
  doctor              Check for broken/stale links and diverged files
  help                Show this help

Paths may be given as ~/.config/foo, foo (relative to ~/.config), or .zshrc.
Set DOTFILES_REPO for another checkout, DOTFILES_SET for another set folder.
EOF
}

check_repo() {
    [[ -d "$SRC" ]] || die "No '$SET_NAME' folder in $REPO (set DOTFILES_REPO / DOTFILES_SET?)"
}

src_for()     { [[ "$1" == ".zshrc" ]] && printf '%s' "$SRC/.zshrc"  || printf '%s' "$SRC/$1"; }

# A set may carry .dotfiles-map: "relative/prefix<tab>/absolute/destination".
# Lines without a tab use $HOME/.config/<prefix>. Longest matching prefix wins.
dest_for() {
    local rel="$1" from to rest best_from="" best_to="" map="$SRC/.dotfiles-map"
    if [[ -r "$map" ]]; then
        while IFS=$'\t' read -r from to || [[ -n "$from" ]]; do
            from="${from#"${from%%[![:space:]]*}"}"; from="${from%"${from##*[![:space:]]}"}"
            to="${to#"${to%%[![:space:]]*}"}"; to="${to%"${to##*[![:space:]]}"}"
            [[ -n "$from" && -n "$to" ]] || continue
            to="${to/#\~/$HOME}"
            if [[ "$rel" == "$from" || "$rel" == "$from"/* ]] && (( ${#from} > ${#best_from} )); then
                best_from="$from"; best_to="$to"
            fi
        done < "$map"
    fi
    if [[ -n "$best_from" ]]; then
        rest="${rel#"$best_from"}"; rest="${rest#/}"
        printf '%s' "$best_to/$rest"
        return 0
    fi
    [[ "$rel" == ".zshrc" ]] && printf '%s' "$HOME/.zshrc" || printf '%s' "$CONFIG_DIR/$rel"
}

is_generated() {
    local rel="$1" g
    for g in "${GENERATED_FILES[@]}"; do [[ "$rel" == "$g" ]] && return 0; done
    return 1
}
is_user_owned() {
    local rel="$1" p
    for p in "${USER_OWNED[@]}"; do [[ "$rel" == $p ]] && return 0; done
    return 1
}
is_do_not_link() {
    local rel="$1" p
    for p in "${DO_NOT_LINK[@]}"; do [[ "$rel" == $p ]] && return 0; done
    return 1
}
# A set can carry a .dotfiles-force file (one glob per line) for paths that
# must be linked even when they match the global skip/user-owned lists.
is_forced() {
    local rel="$1" pattern file="$SRC/.dotfiles-force"
    [[ -r "$file" ]] || return 1
    while IFS= read -r pattern || [[ -n "$pattern" ]]; do
        pattern="${pattern%%#*}"
        pattern="${pattern#"${pattern%%[![:space:]]*}"}"
        pattern="${pattern%"${pattern##*[![:space:]]}"}"
        [[ -n "$pattern" ]] || continue
        [[ "$rel" == $pattern ]] && return 0
    done < "$file"
    return 1
}
is_ignored() {
    is_forced "$1" && return 1
    is_generated "$1" || is_user_owned "$1" || is_do_not_link "$1"
}
ignore_label() {
    if is_do_not_link "$1"; then printf 'SKIP'; else printf 'LOCAL'; fi
}

iter_files() {
    find "$SRC" \( -type f -o -type l \) -not -path '*/.git/*' -printf '%P\n' | LC_ALL=C sort
}

state_of() {
    local rel="$1" src dest
    src="$(src_for "$rel")"; dest="$(dest_for "$rel")"
    if [[ -L "$dest" ]]; then
        if [[ "$(readlink -f "$dest" 2>/dev/null)" == "$(readlink -f "$src" 2>/dev/null)" ]]; then
            printf 'LINKED'
        else
            printf 'STALE'
        fi
    elif [[ -e "$dest" ]]; then
        if cmp -s "$src" "$dest"; then printf 'COPIED'; else printf 'DIVERGED'; fi
    else
        printf 'MISSING'
    fi
}

state_color() {
    case "$1" in
        LINKED)   printf '%s%s%s' "$C_GREEN" "$1" "$C_OFF" ;;
        COPIED)   printf '%s%s%s' "$C_DIM" "$1" "$C_OFF" ;;
        DIVERGED) printf '%s%s%s' "$C_YELLOW" "$1" "$C_OFF" ;;
        *)        printf '%s%s%s' "$C_RED" "$1" "$C_OFF" ;;
    esac
}

normalize_rel() {
    local p="$1"
    p="${p%/}"
    case "$p" in
        "$CONFIG_DIR"/*) p="${p#"$CONFIG_DIR"/}" ;;
        "$HOME/.zshrc")  p=".zshrc" ;;
        "~/.config"/*)   p="${p#"~"/.config/}" ;;
        "~"/*)           die "Only ~/.config files and ~/.zshrc are managed: $1" ;;
        /*)              die "Outside the managed tree: $1" ;;
    esac
    [[ -n "$p" && "$p" != *'..'* ]] || die "Invalid path: $1"
    printf '%s' "$p"
}

# Keep the rule: every set is one folder. Repos often ship a .config/ tree
# (sometimes a nested duplicate); flatten it into the set folder before use.
normalize_set() {
    local base="$1" cand item rel dest moved=0
    for cand in "$base/.config" "$base/dotfiles/.config" "$base/config"; do
        [[ -d "$cand" ]] || continue
        info "Flattening $cand -> $base/"
        while IFS= read -r -d '' item; do
            rel="${item#"$cand"/}"
            dest="$base/$rel"
            if [[ -e "$dest" || -L "$dest" ]]; then
                warn "$rel already exists in the set folder — left in place"
                continue
            fi
            mkdir -p "$(dirname "$dest")"
            mv "$item" "$dest" || die "Could not move $rel"
            ((moved++))
        done < <(find "$cand" -mindepth 1 -maxdepth 1 -print0)
        rmdir "$cand" 2>/dev/null || true
    done
    [[ $moved -eq 0 ]] || ok "Moved $moved item(s) into $(basename "$base")/"
}

link_one() {
    local rel="$1" force="$2" src dest state
    src="$(src_for "$rel")"; dest="$(dest_for "$rel")"
    state="$(state_of "$rel")"
    [[ "$state" == LINKED ]] && { ok "$rel already linked"; return 0; }
    if [[ "$state" == COPIED || "$state" == DIVERGED ]]; then
        if [[ $force -ne 1 ]]; then
            warn "$rel: real file kept (use --force to replace; original is backed up)"
            return 0
        fi
        mkdir -p "$BACKUP_DIR/config/$(dirname "$rel")"
        mv "$dest" "$BACKUP_DIR/config/$rel"
    fi
    mkdir -p "$(dirname "$dest")"
    ln -sfn "$src" "$dest" || die "Failed to link $rel"
    ok "Linked $rel"
}

cmd_normalize() {
    check_repo
    local name="${1:-$SET_NAME}" base
    [[ "$name" =~ ^[A-Za-z0-9._-]+$ ]] || die "Invalid set name: $name"
    base="$REPO/$name"
    [[ -d "$base" ]] || die "No such set folder: $base"
    normalize_set "$base"
}

cmd_clone() {
    [[ $# -ge 1 ]] || die "Usage: dotfiles clone <url> [name] [--activate]"
    command -v git >/dev/null 2>&1 || die "git is required"
    local url="$1" activate=0 name="" arg target derived
    shift
    for arg in "$@"; do
        case "$arg" in
            --activate|--link) activate=1 ;;
            -*) die "Unknown option: $arg" ;;
            *) [[ -z "$name" ]] && name="$arg" || die "Too many arguments" ;;
        esac
    done
    derived="${url%.git}"; derived="${derived%/}"; derived="${derived##*/}"
    name="${name:-$derived}"
    [[ "$name" =~ ^[A-Za-z0-9._-]+$ ]] || die "Invalid set name: $name"
    target="$REPO/$name"
    [[ ! -e "$target" && ! -L "$target" ]] || die "$target already exists"
    info "Cloning $url -> $target ..."
    git clone "$url" "$target" || die "git clone failed"
    normalize_set "$target"
    ok "Set '$name' is in one folder: $target"
    if [[ $activate -eq 1 ]]; then
        info "Linking set '$name' into ~/.config ..."
        DOTFILES_SET="$name" bash "$0" link || die "activation failed"
    else
        info "Activate with: DOTFILES_SET=$name dotfiles link"
    fi
}

cmd_get() {
    [[ $# -ge 1 ]] || die "Usage: dotfiles get <url> [relative/path] [--force]"
    normalize_set "$SRC"
    command -v curl >/dev/null 2>&1 || command -v wget >/dev/null 2>&1 \
        || die "curl or wget is required"
    local url="$1" rel="" force=0 arg src
    shift
    for arg in "$@"; do
        case "$arg" in
            --force) force=1 ;;
            -*) die "Unknown option: $arg" ;;
            *) [[ -z "$rel" ]] && rel="$arg" || die "Too many arguments" ;;
        esac
    done
    [[ -n "$rel" ]] || rel="$(basename "${url%%\?*}")"
    rel="$(normalize_rel "$rel")"
    src="$SRC/$rel"
    if [[ ! -e "$src" && ! -L "$src" ]] || [[ $force -eq 1 ]]; then
        mkdir -p "$(dirname "$src")"
    else
        die "Already in set: $rel (use --force to replace)"
    fi
    if command -v curl >/dev/null 2>&1; then
        curl -fsSL "$url" -o "$src" || die "Download failed"
    else
        wget -qO "$src" "$url" || die "Download failed"
    fi
    ok "Downloaded $rel into $SET_NAME/"
    link_one "$rel" "$force"
}

# Stop all desktop shells managed by the sets, regardless of what the state
# file says. Installers and manual `qs` launches bypass that state.
stop_known_shells() {
    local stopped=0
    if command -v qs >/dev/null 2>&1; then
        local target
        for target in "$CONFIG_DIR/quickshell/nothing" "$CONFIG_DIR/quickshell/sekaipop" \
                      "$CONFIG_DIR/quickshell"; do
            if qs kill -p "$target" >/dev/null 2>&1; then
                stopped=1
            fi
        done
        # A default config can also be started as a bare `qs -d`.
        local pid args
        for pid in $(pgrep -x qs 2>/dev/null || true); do
            args="$(tr '\0' ' ' < "/proc/$pid/cmdline" 2>/dev/null || true)"
            [[ "$args" == *"qs -d"* ]] && { kill "$pid" 2>/dev/null || true; stopped=1; }
        done
    fi
    if command -v serpantinumd >/dev/null 2>&1; then
        serpantinumd stop >/dev/null 2>&1 && stopped=1 || true
    fi
    [[ $stopped -eq 1 ]] && sleep 1
    return 0
}

# Sets are separate: activating one removes the other set's links, stops its
# shell, links and starts the new one. No two shells run at once.
cmd_activate() {
    [[ $# -ge 1 ]] || die "Usage: dotfiles activate <set> [--no-start]"
    local new="$1" no_start=0 old=""
    shift
    [[ "${1:-}" == "--no-start" ]] && no_start=1
    [[ "$new" =~ ^[A-Za-z0-9._-]+$ ]] || die "Invalid set name: $new"
    [[ -d "$REPO/$new" ]] || die "No such set: $REPO/$new"
    [[ -r "$ACTIVE_FILE" ]] && old="$(tr -d '\r\n' < "$ACTIVE_FILE")"
    if [[ "$old" == "$new" ]]; then ok "$new is already active"; return 0; fi

    # Stop every shell we know, not just the one in the state file: a shell
    # started by its own installer or by hand would otherwise survive the
    # switch and both desktops would draw at once.
    info "Stopping any running dotfile shells ..."
    stop_known_shells

    # Remove links into ANY other set, not just the previous active one,
    # so sets stay separate and no stale shell files survive a switch.
    local link removed=0 setdir roots=("$CONFIG_DIR" "$HOME/.local/share/serpantinum" "$HOME/.local/bin")
    [[ -e "$REPO/$new/.zshrc" ]] && roots+=("$HOME/.zshrc")
    for setdir in "$REPO"/*; do
        [[ -d "$setdir" && "$setdir" != "$REPO/$new" ]] || continue
        while IFS= read -r -d '' link; do
            rm -f "$link" && ((removed++))
        done < <(find "${roots[@]}" -type l -lname "$setdir/*" -print0 2>/dev/null)
    done
    info "Removed $removed link(s) owned by other sets"

    DOTFILES_SET="$new" bash "$0" link --force || die "linking set '$new' failed"
    mkdir -p "$STATE_DIR"
    printf '%s\n' "$new" > "$ACTIVE_FILE"
    mkdir -p "$(dirname "$HOME/.config/dotfiles/env.sh")"
    printf '# Active dotfiles set\nexport DOTFILES_SET=%q\n' "$new" > "$HOME/.config/dotfiles/env.sh"

    if [[ $no_start -eq 0 ]]; then
        case "$new" in
            Nought)      qs -p "$CONFIG_DIR/quickshell/nothing" -d >/dev/null 2>&1 || warn "could not start Nought shell" ;;
            43pr)        qs -d >/dev/null 2>&1 || warn "could not start 43pr shell" ;;
            Sekaipop)    qs -c sekaipop -d >/dev/null 2>&1 || warn "could not start Sekaipop shell" ;;
            Serpantinum) if command -v serpantinumd >/dev/null 2>&1; then
                             setsid serpantinumd start >/dev/null 2>&1 < /dev/null &
                         else
                             warn "serpantinumd not found"
                         fi ;;
        esac
        hyprctl reload >/dev/null 2>&1 || warn "hyprctl reload failed"
    fi
    ok "Active set: $new"
}

# A set folder: a cloned repo (.git), a mapped layout, or a plain config tree.
# The old nested "dotfiles/" checkout is not one of our sets.
is_set_dir() {
    local d="$1" name
    [[ -d "$d" ]] || return 1
    name="$(basename "$d")"
    [[ "$name" != "dotfiles" ]] || return 1
    [[ -f "$d/.dotfiles-map" || -d "$d/.git" || -d "$d/hypr" || -d "$d/quickshell" \
       || -f "$d/.zshrc" || -d "$d/src" || -d "$d/kitty" ]]
}

cmd_sets() {
    [[ -d "$REPO" ]] || die "No dotfiles repo at $REPO"
    local d name active=""
    [[ -r "$ACTIVE_FILE" ]] && active="$(tr -d '\r\n' < "$ACTIVE_FILE")"
    for d in "$REPO"/*; do
        is_set_dir "$d" || continue
        name="$(basename "$d")"
        if [[ "$name" == "$active" ]]; then
            printf '%-22s %s\n' "$name" "${C_GREEN}active${C_OFF}"
        else
            printf '%-22s %s\n' "$name" "dormant"
        fi
    done
}

# Deactivate stops the active set's shell and removes only its links. The set
# folder and all files stay untouched, so activate <name> can bring it back.
cmd_deactivate() {
    local active="" link removed=0 roots
    [[ -r "$ACTIVE_FILE" ]] && active="$(tr -d '\r\n' < "$ACTIVE_FILE")"
    if [[ -z "$active" ]]; then
        info "No active set to deactivate"
        return 0
    fi

    info "Stopping any running dotfile shells ..."
    stop_known_shells

    roots=("$CONFIG_DIR" "$HOME/.local/share/serpantinum" "$HOME/.local/bin")
    [[ -e "$REPO/$active/.zshrc" ]] && roots+=("$HOME/.zshrc")
    while IFS= read -r -d '' link; do
        rm -f "$link" && ((removed++))
    done < <(find "${roots[@]}" -type l -lname "$REPO/$active/*" -print0 2>/dev/null)

    rm -f "$ACTIVE_FILE"
    mkdir -p "$(dirname "$HOME/.config/dotfiles/env.sh")"
    printf '# No active dotfiles set\n' > "$HOME/.config/dotfiles/env.sh"
    ok "Deactivated '$active' ($removed link(s) removed; files untouched)"
}

cmd_status() {
    check_repo
    local rel state linked=0 copied=0 diverged=0 missing=0 stale=0 ignored=0
    printf '%s%-42s %s%s\n' "$C_BLUE" "FILE" "STATE" "$C_OFF"
    while IFS= read -r rel; do
        [[ -n "$rel" ]] || continue
        if is_ignored "$rel"; then
            printf '%-42s %s\n' "$rel" "${C_DIM}$(ignore_label "$rel")${C_OFF}"
            ((ignored++))
            continue
        fi
        state="$(state_of "$rel")"
        case "$state" in
            LINKED)   ((linked++)) ;;
            COPIED)   ((copied++)) ;;
            DIVERGED) ((diverged++)) ;;
            MISSING)  ((missing++)) ;;
            STALE)    ((stale++)) ;;
        esac
        printf '%-42s %s\n' "$rel" "$(state_color "$state")"
    done < <(iter_files)
    printf '\n%s linked, %s copied, %s diverged, %s missing, %s stale, %s local\n' \
        "$linked" "$copied" "$diverged" "$missing" "$stale" "$ignored"
}

cmd_list() {
    check_repo
    local rel all=0
    [[ "${1:-}" == "--all" ]] && all=1
    while IFS= read -r rel; do
        [[ -n "$rel" ]] || continue
        if [[ $all -eq 0 ]] && is_ignored "$rel"; then continue; fi
        printf '%s\n' "$rel"
    done < <(iter_files)
}

cmd_diff() {
    check_repo
    local rel state src dest found=0
    if [[ $# -gt 0 && -n "${1:-}" ]]; then
        rel="$(normalize_rel "$1")"
        [[ -e "$(src_for "$rel")" ]] || die "Not in repo: $rel"
        state="$(state_of "$rel")"
        if [[ "$state" == LINKED ]]; then ok "$rel: identical (symlink)"; return 0; fi
        diff -u "$(src_for "$rel")" "$(dest_for "$rel")" || true
        return 0
    fi
    while IFS= read -r rel; do
        is_ignored "$rel" && continue
        state="$(state_of "$rel")"
        [[ "$state" == DIVERGED ]] || continue
        found=1
        printf '%s--- %s (repo) vs %s (home) ---%s\n' "$C_BLUE" "$rel" "$(dest_for "$rel")" "$C_OFF"
        diff -u "$(src_for "$rel")" "$(dest_for "$rel")" || true
    done < <(iter_files)
    [[ $found -eq 0 ]] && ok "No diverged files"
}

cmd_link() {
    check_repo
    local dry=0 force=0 arg rel src dest state linked=0 kept=0 backed=0
    for arg in "$@"; do
        case "$arg" in
            --dry-run) dry=1 ;;
            --force)   force=1 ;;
            *)         die "Unknown option: $arg" ;;
        esac
    done
    # Every link operation first enforces the one-folder-per-set layout.
    [[ $dry -eq 1 ]] || normalize_set "$SRC"
    while IFS= read -r rel; do
        [[ -n "$rel" ]] || continue
        is_ignored "$rel" && continue
        state="$(state_of "$rel")"
        [[ "$state" == LINKED ]] && continue
        src="$(src_for "$rel")"; dest="$(dest_for "$rel")"
        if [[ "$state" == COPIED || "$state" == DIVERGED ]]; then
            if [[ $force -eq 0 ]]; then
                warn "$rel: real file kept (use --force to replace; original is backed up)"
                ((kept++))
                continue
            fi
            if [[ $dry -eq 0 ]]; then
                mkdir -p "$BACKUP_DIR/config/$(dirname "$rel")"
                mv "$dest" "$BACKUP_DIR/config/$rel"
                ((backed++))
            fi
        fi
        if [[ $dry -eq 1 ]]; then
            info "would link $rel -> $src"
            ((linked++))
            continue
        fi
        mkdir -p "$(dirname "$dest")"
        ln -sfn "$src" "$dest" || die "Failed to link $rel"
        ((linked++))
    done < <(iter_files)
    printf '%s linked, %s backed up, %s kept\n' "$linked" "$backed" "$kept"
}

cmd_add() {
    check_repo
    [[ $# -ge 1 ]] || die "Usage: dotfiles add <file> [--force]"
    local force=0 arg
    for arg in "$@"; do [[ "$arg" == "--force" ]] && force=1; done
    local rel src dest
    rel="$(normalize_rel "$1")"
    src="$(src_for "$rel")"; dest="$(dest_for "$rel")"
    [[ -e "$dest" || -L "$dest" ]] || die "Nothing to add at $dest"
    [[ ! -e "$src" && ! -L "$src" ]] || die "Already in repo: $rel"
    [[ ! -L "$dest" ]] || die "Already a symlink: $dest — use 'dotfiles link' to manage it"
    if is_ignored "$rel" && [[ $force -eq 0 ]]; then
        warn "$rel is user-owned/generated; use --force to track it anyway"
        return 1
    fi
    mkdir -p "$(dirname "$src")"
    mv "$dest" "$src" || die "Failed to move $dest"
    ln -s "$src" "$dest" || die "Failed to link $dest"
    ok "Added $rel (now tracked at $src)"
    info "Commit it with: git -C $REPO add $SET_NAME/${rel}"
}

# remove: stop managing something. A single file loses its link and its copy
# in the set (backed up first). --set removes a whole dormant set and every
# link pointing into it; the active set is protected.
cmd_remove() {
    check_repo
    [[ $# -ge 1 ]] || die "Usage: dotfiles remove <file> | dotfiles remove --set <name> [--yes]"

    # A set folder path (or bare set name) is shorthand for --set <name>.
    local first="${1%/}"
    [[ "$first" == "$REPO"/* ]] && first="${first#"$REPO"/}"
    if [[ "$first" != --* && -d "$REPO/$first" ]]; then
        is_set_dir "$REPO/$first" \
            || die "'$first' is a directory but not a dotfiles set"
        shift
        # Bare name is the everyday form: remove it directly (always backed up).
        cmd_remove --set "$first" --yes "$@"
        return $?
    fi

    if [[ "$1" == "--set" ]]; then
        shift
        [[ $# -ge 1 ]] || die "Usage: dotfiles remove --set <name> [--yes]"
        local name="$1" confirm=0 arg target active="" link removed=0
        shift
        for arg in "$@"; do [[ "$arg" == "--yes" ]] && confirm=1; done
        [[ "$name" =~ ^[A-Za-z0-9._-]+$ ]] || die "Invalid set name: $name"
        target="$REPO/$name"
        [[ -d "$target" ]] || die "No such set: $target"
        [[ -r "$ACTIVE_FILE" ]] && active="$(tr -d '\r\n' < "$ACTIVE_FILE")"
        [[ "$active" != "$name" ]] || die "Set '$name' is active — activate another set first"
        if [[ $confirm -ne 1 ]]; then
            info "Would remove set '$name' ($target) and all links into it."
            warn "Re-run with --yes to confirm."
            return 1
        fi
        mkdir -p "$BACKUP_DIR"
        tar -czf "$BACKUP_DIR/removed-set-$name.tar.gz" -C "$REPO" "$name" \
            || die "set backup failed"
        while IFS= read -r -d '' link; do
            rm -f "$link" && ((removed++))
        done < <(find "$CONFIG_DIR" "$HOME/.zshrc" \
                      "$HOME/.local/share/serpantinum" "$HOME/.local/bin" \
                      -type l -lname "$target/*" -print0 2>/dev/null)
        rm -rf "$target" || die "could not remove $target"
        ok "Removed set '$name' ($removed link(s)); backup: $BACKUP_DIR/removed-set-$name.tar.gz"
        return 0
    fi

    local rel dest src backup
    rel="$(normalize_rel "$1")"
    src="$(src_for "$rel")"; dest="$(dest_for "$rel")"
    [[ -e "$src" || -L "$src" ]] || die "Not in the current set: $rel"
    [[ -d "$src" && ! -L "$src" ]] \
        && die "'$rel' is a directory — use: dotfiles remove --set <name>"
    backup="$BACKUP_DIR/removed/config/$rel"
    mkdir -p "$(dirname "$backup")"
    cp -a "$src" "$backup" || die "backup failed"
    [[ -L "$dest" ]] && rm -f "$dest"
    rm -f "$src" || die "could not remove $src"
    rmdir "$(dirname "$src")" 2>/dev/null || true
    ok "Removed $rel (link gone; backup: $backup)"
}

# Show what exists in ~/.config but is not in the active set, or adopt it:
# the real file moves into the set and a symlink takes its place. Nothing is
# deleted, and any dormant set stays untouched.
cmd_adopt() {
    check_repo
    if [[ $# -eq 0 ]]; then
        local entry rel
        info "Unmanaged entries in $CONFIG_DIR (pass a path to adopt):"
        while IFS= read -r entry; do
            rel="${entry#"$CONFIG_DIR"/}"
            [[ -e "$SRC/$rel" || -L "$SRC/$rel" ]] && continue
            printf '  %s\n' "$rel"
        done < <(find "$CONFIG_DIR" -mindepth 1 -maxdepth 1 -print 2>/dev/null | LC_ALL=C sort)
        return 0
    fi
    local force=0 path arg
    for arg in "$@"; do [[ "$arg" == "--force" ]] && force=1; done
    for arg in "$@"; do
        [[ "$arg" == "--force" ]] && continue
        path="${arg%/}"
        [[ "$path" == "$CONFIG_DIR"/* ]] && path="${path#"$CONFIG_DIR"/}"
        if [[ $force -eq 1 ]]; then
            cmd_add "$path" --force || warn "could not adopt $path"
        else
            cmd_add "$path" || warn "could not adopt $path"
        fi
    done
}

cmd_unlink() {
    check_repo
    [[ $# -ge 1 ]] || die "Usage: dotfiles unlink <file>"
    local rel dest src tmp
    rel="$(normalize_rel "$1")"
    dest="$(dest_for "$rel")"; src="$(src_for "$rel")"
    [[ -L "$dest" ]] || die "Not a symlink: $dest"
    [[ "$(readlink -f "$dest" 2>/dev/null)" == "$(readlink -f "$src" 2>/dev/null)" ]] \
        || die "Symlink does not point into this repo: $dest"
    tmp="$(mktemp)"
    cp -L --preserve=mode,timestamps "$src" "$tmp" || die "Copy failed"
    rm -f "$dest"
    mv "$tmp" "$dest" || die "Move failed"
    ok "$rel is now a real file (future repo updates will not reach it)"
}

cmd_backup() {
    check_repo
    mkdir -p "$BACKUP_DIR"
    # Only real, locally-modified managed files need a backup. Symlinks are
    # reproducible from the repo, and app caches do not belong in a dotfiles backup.
    local rel state paths=()
    while IFS= read -r rel; do
        is_ignored "$rel" && continue
        state="$(state_of "$rel")"
        [[ "$state" == COPIED || "$state" == DIVERGED ]] && paths+=(".config/$rel")
    done < <(iter_files)
    if [[ ${#paths[@]} -eq 0 ]]; then
        ok "Nothing to back up — all managed files are links into the repo"
        return 0
    fi
    tar -czf "$BACKUP_DIR/config.tar.gz" -C "$HOME" "${paths[@]}" || die "Backup failed"
    ok "Backed up ${#paths[@]} local file(s): $BACKUP_DIR/config.tar.gz"
}

cmd_update() {
    check_repo
    local packages=0
    [[ "${1:-}" == "--packages" ]] && { packages=1; shift; }
    info "Pulling $REPO ..."
    git -C "$REPO" pull --rebase --autostash || die "git pull failed"
    cmd_link
    if [[ $packages -eq 1 ]]; then
        info "Running install.sh ..."
        exec bash "$REPO/install.sh"
    fi
    info "Tip: run 'dotfiles install' if packages or the theme also need updating."
}

cmd_install() {
    [[ -f "$REPO/install.sh" ]] || die "No install.sh in $REPO"
    exec bash "$REPO/install.sh" "$@"
}

cmd_doctor() {
    check_repo
    local issues=0 rel count broken
    git -C "$REPO" rev-parse --is-inside-work-tree >/dev/null 2>&1 \
        || { bad "$REPO is not a git repository"; ((issues++)); }
    # Only links that belong to this repo matter; app lock files and .bak
    # symlinks are normal and should not be reported as problems.
    broken="$(find "$CONFIG_DIR" -type l -lname "$SRC/*" -print 2>/dev/null | while IFS= read -r link; do
        [[ "$link" == *.bak* ]] && continue   # stale backup artifacts, not active config
        [[ -e "$link" ]] || printf '%s\n' "$link"
    done)"
    if [[ -n "$broken" ]]; then
        bad "Broken links into this repo:"
        printf '%s\n' "$broken"
        ((issues++))
    fi
    if [[ -L "$HOME/.zshrc" && ! -e "$HOME/.zshrc" ]]; then
        bad "Broken symlink: ~/.zshrc"; ((issues++))
    fi
    count=0
    while IFS= read -r rel; do
        is_ignored "$rel" && continue
        [[ "$(state_of "$rel")" == DIVERGED ]] && ((count++))
    done < <(iter_files)
    if [[ $count -gt 0 ]]; then
        warn "$count diverged file(s) — see 'dotfiles diff'"
        ((issues++))
    fi
    if [[ $issues -eq 0 ]]; then ok "Everything looks healthy"; else die "$issues problem(s) found"; fi
}

main() {
    [[ $# -ge 1 ]] || { usage; exit 1; }
    local cmd="$1"; shift
    case "$cmd" in
        sets)    cmd_sets "$@" ;;
        status)  cmd_status "$@" ;;
        list)    cmd_list "$@" ;;
        diff)    cmd_diff "$@" ;;
        link)    cmd_link "$@" ;;
        clone)   cmd_clone "$@" ;;
        get)     cmd_get "$@" ;;
        normalize) cmd_normalize "$@" ;;
        activate)  cmd_activate "$@" ;;
        deactivate) cmd_deactivate "$@" ;;
        adopt)   cmd_adopt "$@" ;;
        add)     cmd_add "$@" ;;
        unlink)  cmd_unlink "$@" ;;
        remove)  cmd_remove "$@" ;;
        backup)  cmd_backup "$@" ;;
        update)  cmd_update "$@" ;;
        install) cmd_install "$@" ;;
        doctor)  cmd_doctor "$@" ;;
        help|-h|--help) usage ;;
        *)       bad "Unknown command: $cmd"; usage >&2; exit 1 ;;
    esac
}

main "$@"
