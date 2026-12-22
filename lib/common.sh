#!/usr/bin/env bash
# Shared helper functions for Brew_Setup scripts.

DRY_RUN="${DRY_RUN:-0}"

log() {
    printf '[%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*"
}

warn() {
    printf '[%s] WARNING: %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" >&2
}

die() {
    printf '[%s] ERROR: %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" >&2
    exit 1
}

is_dry_run() {
    [[ "$DRY_RUN" == "1" ]]
}

# Execute a command, or print it when --dry-run is enabled.
run() {
    if is_dry_run; then
        printf '[dry-run]'
        local arg
        for arg in "$@"; do
            printf ' %q' "$arg"
        done
        printf '\n'
    else
        "$@"
    fi
}

# Fail if not running as root (skipped during --dry-run).
require_root() {
    if is_dry_run; then
        return 0
    fi
    if [[ "$(id -u)" -ne 0 ]]; then
        die "This step must be run as root (use: sudo ./setup.sh)."
    fi
}

# Read non-empty, non-comment package names from a package list file.
read_packages() {
    local file="$1"
    [[ -f "$file" ]] || return 0
    awk '
        {
            sub(/[[:space:]]*#.*/, "")
            gsub(/^[[:space:]]+|[[:space:]]+$/, "")
            if (length($0) > 0) print $0
        }
    ' "$file"
}

# Ensure nothing under $1 (excluding symlinks) is group- or world-writable.
tighten_readonly_permissions() {
    local prefix="$1"
    if is_dry_run; then
        run find "$prefix" -not -type l -perm /022 -exec chmod go-w '{}' +
        return 0
    fi
    if [[ -d "$prefix" ]]; then
        find "$prefix" -not -type l -perm /022 -exec chmod go-w '{}' +
    fi
}
