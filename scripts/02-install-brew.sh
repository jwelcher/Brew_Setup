#!/usr/bin/env bash
# Step 2 (run as brewadmin, never as root):
#   - Clone/initialize Homebrew directly in /opt/homebrew (no sudo needed).
#   - Install any formulae listed in brew_packages.txt that are not yet installed.
#   - Verify /opt/homebrew permissions stay RW for brewadmin and RO for everyone else.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEFAULT_HOME="/var/brewadmin"

if [[ -f "$DEFAULT_HOME/etc/config.env" && -f "$DEFAULT_HOME/etc/common.sh" && "${DRY_RUN:-0}" != "1" ]]; then
    CONFIG_FILE="$DEFAULT_HOME/etc/config.env"
    COMMON_FILE="$DEFAULT_HOME/etc/common.sh"
    PACKAGES_FILE="$DEFAULT_HOME/etc/brew_packages.txt"
else
    REPO_DIR="${REPO_DIR:-$(cd "$SCRIPT_DIR/.." && pwd)}"
    CONFIG_FILE="$REPO_DIR/config.env"
    COMMON_FILE="$REPO_DIR/lib/common.sh"
    PACKAGES_FILE="$REPO_DIR/brew_packages.txt"
fi

# shellcheck source=../config.env
source "$CONFIG_FILE"
# shellcheck source=../lib/common.sh
source "$COMMON_FILE"

umask 022

if ! is_dry_run; then
    current_user="$(id -un)"
    if [[ "$current_user" != "$BREW_USER" ]]; then
        die "Run this script as '$BREW_USER' (e.g., cd $BREW_HOME && sudo -u $BREW_USER -H /bin/bash $BREW_HOME/bin/02-install-brew.sh)."
    fi
    cd "$BREW_HOME"
fi

export HOME="$BREW_HOME"
export HOMEBREW_CACHE="$BREW_HOME/cache"
export HOMEBREW_LOGS="$BREW_HOME/logs"
export HOMEBREW_TEMP="$BREW_HOME/tmp"
export HOMEBREW_NO_ANALYTICS=1
if [[ "${BUILD_FROM_SOURCE:-0}" == "1" ]]; then
    export HOMEBREW_BUILD_FROM_SOURCE=1
    log "Building formulae from source (HOMEBREW_BUILD_FROM_SOURCE=1)."
fi
export PATH="$BREW_PREFIX/bin:/usr/bin:/bin:/usr/sbin:/sbin"

# 1. Initialize Homebrew repository in /opt/homebrew if not already present.
if [[ -x "$BREW_PREFIX/bin/brew" && -d "$BREW_PREFIX/.git" ]]; then
    log "Homebrew is already installed at $BREW_PREFIX."
else
    log "Initializing Homebrew repository in $BREW_PREFIX..."
    run git -C "$BREW_PREFIX" init -q
    run git -C "$BREW_PREFIX" config remote.origin.url https://github.com/Homebrew/brew
    run git -C "$BREW_PREFIX" config remote.origin.fetch '+refs/heads/*:refs/remotes/origin/*'
    run git -C "$BREW_PREFIX" config --bool fetch.prune true
    run git -C "$BREW_PREFIX" fetch --force --tags origin master

    if is_dry_run; then
        log "[dry-run] Would check out latest Homebrew release tag (or origin/master fallback)"
    else
        latest_tag="$(git -C "$BREW_PREFIX" tag -l --sort=-version:refname | head -n 1 || true)"
        if [[ -n "$latest_tag" ]]; then
            log "Checking out Homebrew tag $latest_tag..."
            git -C "$BREW_PREFIX" checkout --force -B stable "$latest_tag"
        else
            log "Checking out origin/master..."
            git -C "$BREW_PREFIX" checkout --force -B stable origin/master
        fi
    fi

    log "Running initial 'brew update --force --quiet'..."
    run "$BREW_PREFIX/bin/brew" update --force --quiet
fi

# 2. Install packages from brew_packages.txt (idempotent).
packages=()
while IFS= read -r pkg; do
    packages+=("$pkg")
done < <(read_packages "$PACKAGES_FILE")

if [[ ${#packages[@]} -eq 0 ]]; then
    log "No packages listed in $PACKAGES_FILE."
else
    log "Checking ${#packages[@]} package(s) from $PACKAGES_FILE..."
    export HOMEBREW_NO_AUTO_UPDATE=1
    for pkg in "${packages[@]}"; do
        if ! is_dry_run && [[ -x "$BREW_PREFIX/bin/brew" ]] && "$BREW_PREFIX/bin/brew" list --formula --versions "$pkg" >/dev/null 2>&1; then
            log "Already installed: $pkg"
            continue
        fi
        log "Installing: $pkg"
        run "$BREW_PREFIX/bin/brew" install "$pkg"
    done
fi

# 3. Ensure /opt/homebrew stays read-only for everyone except brewadmin.
log "Verifying read-only permissions for non-owners under $BREW_PREFIX..."
tighten_readonly_permissions "$BREW_PREFIX"
log "Homebrew setup complete."
