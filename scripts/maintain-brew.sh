#!/usr/bin/env bash
# Daily Homebrew maintenance script run as brewadmin (via cron or manually).
# Installed to /var/brewadmin/bin/maintain-brew.sh by 01-init-brewadmin.sh.
set -euo pipefail

BREW_HOME="${BREW_HOME:-/var/brewadmin}"
CONFIG_FILE="$BREW_HOME/etc/config.env"
COMMON_FILE="$BREW_HOME/etc/common.sh"
PACKAGES_FILE="$BREW_HOME/etc/brew_packages.txt"

if [[ ! -f "$CONFIG_FILE" || ! -f "$COMMON_FILE" ]]; then
    printf 'ERROR: Missing config.env or common.sh under %s/etc.\n' "$BREW_HOME" >&2
    exit 1
fi

# shellcheck source=../config.env
source "$CONFIG_FILE"
# shellcheck source=../lib/common.sh
source "$COMMON_FILE"

umask 022

export HOME="$BREW_HOME"
export HOMEBREW_CACHE="$BREW_HOME/cache"
export HOMEBREW_LOGS="$BREW_HOME/logs"
export HOMEBREW_TEMP="$BREW_HOME/tmp"
export HOMEBREW_NO_ANALYTICS=1
if [[ "${BUILD_FROM_SOURCE:-0}" == "1" ]]; then
    export HOMEBREW_BUILD_FROM_SOURCE=1
fi
export PATH="$BREW_PREFIX/bin:/usr/bin:/bin:/usr/sbin:/sbin"

LOG_FILE="$BREW_HOME/logs/maintain.log"
mkdir -p "$BREW_HOME/logs" "$BREW_HOME/cache" "$BREW_HOME/tmp"
if [[ "${DRY_RUN:-0}" != "1" ]]; then
    cd "$BREW_HOME"
fi

# Rotate log if it exceeds LOG_MAX_BYTES.
if [[ -f "$LOG_FILE" ]]; then
    log_size="$(stat -f '%z' "$LOG_FILE" 2>/dev/null || echo 0)"
    if [[ "$log_size" -ge "${LOG_MAX_BYTES:-5242880}" ]]; then
        mv -f "$LOG_FILE" "${LOG_FILE}.1"
    fi
fi

# Send all subsequent output to the log file when run non-interactively (cron).
if [[ ! -t 1 && "${DRY_RUN:-0}" != "1" ]]; then
    exec >>"$LOG_FILE" 2>&1
fi

log "=== Starting Homebrew maintenance ==="

if [[ ! -x "$BREW_PREFIX/bin/brew" ]]; then
    die "Homebrew binary not found at $BREW_PREFIX/bin/brew."
fi

log "Running brew update..."
run "$BREW_PREFIX/bin/brew" update

if [[ "${AUTO_SYNC_PACKAGES:-0}" == "1" ]]; then
    log "Syncing packages from $PACKAGES_FILE..."
    while IFS= read -r pkg; do
        if "$BREW_PREFIX/bin/brew" list --formula --versions "$pkg" >/dev/null 2>&1; then
            continue
        fi
        log "Installing new package from list: $pkg"
        run "$BREW_PREFIX/bin/brew" install "$pkg"
    done < <(read_packages "$PACKAGES_FILE")
fi

if [[ "${AUTO_UPGRADE:-0}" == "1" ]]; then
    log "Running brew upgrade..."
    run "$BREW_PREFIX/bin/brew" upgrade
fi

if [[ "${AUTO_CLEANUP:-1}" == "1" ]]; then
    log "Running brew cleanup --prune=30..."
    run "$BREW_PREFIX/bin/brew" cleanup --prune=30
fi

log "Verifying non-owner read-only permissions under $BREW_PREFIX..."
tighten_readonly_permissions "$BREW_PREFIX"

log "=== Homebrew maintenance complete ==="
