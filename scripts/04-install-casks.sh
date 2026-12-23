#!/usr/bin/env bash
# Step 4 (run by a Mac Admin with sudo):
#   - Install GUI casks listed in brew_casks.txt into /Applications.
#   - Homebrew refuses to run as root and brewadmin cannot write /Applications,
#     so this temporarily transfers $BREW_PREFIX ownership to $SUDO_USER (the
#     invoking Mac Admin), runs `brew install --cask` as $SUDO_USER, and then
#     restores brewadmin:brewadmin ownership and read-only permissions on exit.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="${REPO_DIR:-$(cd "$SCRIPT_DIR/.." && pwd)}"

# shellcheck source=../config.env
source "$REPO_DIR/config.env"
# shellcheck source=../lib/common.sh
source "$REPO_DIR/lib/common.sh"

umask 022
require_root

CASKS_FILE="$REPO_DIR/brew_casks.txt"
casks=()
while IFS= read -r cask; do
    casks+=("$cask")
done < <(read_packages "$CASKS_FILE")

if [[ ${#casks[@]} -eq 0 ]]; then
    log "No casks listed in $CASKS_FILE."
    exit 0
fi

ADMIN_USER="${SUDO_USER:-}"
if ! is_dry_run; then
    if [[ -z "$ADMIN_USER" || "$ADMIN_USER" == "root" ]]; then
        die "Run this step with 'sudo ./setup.sh casks' from a Mac Admin account (not a root shell)."
    fi
    if [[ ! -x "$BREW_PREFIX/bin/brew" ]]; then
        die "Homebrew is not installed at $BREW_PREFIX. Run 'sudo ./setup.sh' first."
    fi
fi

ADMIN_DISPLAY="${ADMIN_USER:-<admin-user>}"

restore_ownership() {
    if is_dry_run; then
        run chown -R -h "${BREW_USER}:${BREW_GROUP}" "$BREW_PREFIX"
    elif [[ -d "$BREW_PREFIX" ]]; then
        log "Restoring ${BREW_USER}:${BREW_GROUP} ownership on $BREW_PREFIX..."
        chown -R -h "${BREW_USER}:${BREW_GROUP}" "$BREW_PREFIX"
    fi
    tighten_readonly_permissions "$BREW_PREFIX"
}
trap restore_ownership EXIT

log "Temporarily granting $BREW_PREFIX ownership to '$ADMIN_DISPLAY' for cask installs..."
run chown -R -h "$ADMIN_USER" "$BREW_PREFIX"

log "Checking ${#casks[@]} cask(s) from $CASKS_FILE..."
for cask in "${casks[@]}"; do
    if ! is_dry_run && sudo -u "$ADMIN_USER" -H "$BREW_PREFIX/bin/brew" list --cask --versions "$cask" >/dev/null 2>&1; then
        log "Already installed: $cask"
        continue
    fi
    log "Installing cask: $cask"
    run sudo -u "$ADMIN_USER" -H env HOMEBREW_NO_ANALYTICS=1 HOMEBREW_NO_AUTO_UPDATE=1 "$BREW_PREFIX/bin/brew" install --cask "$cask"
done

log "Cask setup complete."
