#!/usr/bin/env bash
# Remove an existing Homebrew installation (/opt/homebrew) and any prior
# Brew_Setup state (brewadmin user/group, /var/brewadmin, cron job) so you can
# start from a clean slate with `sudo ./setup.sh`.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="${REPO_DIR:-$(cd "$SCRIPT_DIR/.." && pwd)}"

# shellcheck source=../config.env
source "$REPO_DIR/config.env"
# shellcheck source=../lib/common.sh
source "$REPO_DIR/lib/common.sh"

ASSUME_YES="${ASSUME_YES:-0}"
require_root

log "The following will be removed:"
log "  - Crontab for user '$BREW_USER' (if present)"
log "  - Directory: $BREW_PREFIX (if present)"
log "  - Directory: $BREW_HOME (if present)"
log "  - Local user '$BREW_USER' and group '$BREW_GROUP' (if present)"
log "  - System Homebrew cache: /Library/Caches/Homebrew (if present)"

if ! is_dry_run && [[ "$ASSUME_YES" != "1" ]]; then
    printf '\nType YES to permanently delete the items above: '
    read -r reply
    if [[ "$reply" != "YES" ]]; then
        log "Aborted."
        exit 1
    fi
fi

# 1. Remove brewadmin's crontab.
if dscl . -read "/Users/$BREW_USER" >/dev/null 2>&1; then
    if is_dry_run; then
        run crontab -u "$BREW_USER" -r
    else
        crontab -u "$BREW_USER" -r >/dev/null 2>&1 || true
    fi
fi

# 2. Remove /opt/homebrew and /var/brewadmin.
if [[ -e "$BREW_PREFIX" || -L "$BREW_PREFIX" ]]; then
    log "Removing $BREW_PREFIX..."
    run rm -rf "$BREW_PREFIX"
fi

if [[ -e "$BREW_HOME" || -L "$BREW_HOME" ]]; then
    log "Removing $BREW_HOME..."
    run rm -rf "$BREW_HOME"
fi

if [[ -e "/Library/Caches/Homebrew" ]]; then
    log "Removing /Library/Caches/Homebrew..."
    run rm -rf /Library/Caches/Homebrew
fi

if [[ -n "${SUDO_USER:-}" && -d "/Users/${SUDO_USER}/Library/Caches/Homebrew" ]]; then
    log "Removing /Users/${SUDO_USER}/Library/Caches/Homebrew..."
    run rm -rf "/Users/${SUDO_USER}/Library/Caches/Homebrew"
fi

# 3. Remove brewadmin user and group.
if dscl . -read "/Users/$BREW_USER" >/dev/null 2>&1; then
    log "Deleting user '$BREW_USER'..."
    run dscl . -delete "/Users/$BREW_USER"
fi

if dscl . -read "/Groups/$BREW_GROUP" >/dev/null 2>&1; then
    log "Deleting group '$BREW_GROUP'..."
    run dscl . -delete "/Groups/$BREW_GROUP"
fi

log "Nuke complete. You can now run: sudo ./setup.sh"
