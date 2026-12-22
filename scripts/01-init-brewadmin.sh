#!/usr/bin/env bash
# Step 1 (run as Mac Admin / root):
#   - Verify Xcode Command Line Tools are installed.
#   - Create hidden, non-admin UNIX group & user "brewadmin" (UID/GID 400-499).
#   - Create /opt/homebrew and standard subdirectories owned by brewadmin:brewadmin
#     with mode 0755 (RW by brewadmin, RO by everyone else).
#   - Create /var/brewadmin and install readable copies of scripts, config, and
#     brew_packages.txt so brewadmin does not need access to an admin's home dir.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="${REPO_DIR:-$(cd "$SCRIPT_DIR/.." && pwd)}"

# shellcheck source=../config.env
source "$REPO_DIR/config.env"
# shellcheck source=../lib/common.sh
source "$REPO_DIR/lib/common.sh"

umask 022
require_root

if [[ "$(uname -m)" != "arm64" && "$BREW_PREFIX" == "/opt/homebrew" ]]; then
    warn "Architecture is $(uname -m), not arm64; /opt/homebrew is normally used on Apple Silicon."
fi

if ! xcode-select -p >/dev/null 2>&1; then
    if is_dry_run; then
        warn "Xcode Command Line Tools are not installed (install with: sudo xcode-select --install)."
    else
        die "Xcode Command Line Tools are required. Run 'sudo xcode-select --install' first."
    fi
fi

find_free_id() {
    local kind="$1"
    local attr="$2"
    local used
    used="$(dscl . -list "$kind" "$attr" 2>/dev/null | awk '{ print $2 }')"
    local candidate
    for candidate in $(seq 400 499); do
        if ! printf '%s\n' "$used" | grep -qx "$candidate"; then
            printf '%s\n' "$candidate"
            return 0
        fi
    done
    die "No free ID available in range 400-499 for $kind ($attr)."
}

# 1. Create dedicated group so /opt/homebrew is never group-writable by staff.
if dscl . -read "/Groups/$BREW_GROUP" >/dev/null 2>&1; then
    BREW_GID="$(dscl . -read "/Groups/$BREW_GROUP" PrimaryGroupID | awk '{ print $2 }')"
    log "Group '$BREW_GROUP' already exists (GID $BREW_GID)."
else
    BREW_GID="$(find_free_id /Groups PrimaryGroupID)"
    log "Creating group '$BREW_GROUP' (GID $BREW_GID)..."
    run dscl . -create "/Groups/$BREW_GROUP"
    run dscl . -create "/Groups/$BREW_GROUP" PrimaryGroupID "$BREW_GID"
    run dscl . -create "/Groups/$BREW_GROUP" RealName "Homebrew Admin Group"
    run dscl . -create "/Groups/$BREW_GROUP" Password "*"
fi

# 2. Create hidden, non-admin UNIX account (no GUI login, locked password).
if dscl . -read "/Users/$BREW_USER" >/dev/null 2>&1; then
    BREW_UID="$(dscl . -read "/Users/$BREW_USER" UniqueID | awk '{ print $2 }')"
    log "User '$BREW_USER' already exists (UID $BREW_UID)."
    if dseditgroup -o checkmember -m "$BREW_USER" admin >/dev/null 2>&1; then
        warn "User '$BREW_USER' is currently a member of the 'admin' group! Consider removing it:"
        warn "  sudo dseditgroup -o edit -d $BREW_USER -t user admin"
    fi
else
    BREW_UID="$(find_free_id /Users UniqueID)"
    log "Creating hidden non-admin user '$BREW_USER' (UID $BREW_UID, GID $BREW_GID)..."
    run dscl . -create "/Users/$BREW_USER"
    run dscl . -create "/Users/$BREW_USER" UniqueID "$BREW_UID"
    run dscl . -create "/Users/$BREW_USER" PrimaryGroupID "$BREW_GID"
    run dscl . -create "/Users/$BREW_USER" RealName "Homebrew Admin"
    run dscl . -create "/Users/$BREW_USER" UserShell /usr/bin/false
    run dscl . -create "/Users/$BREW_USER" NFSHomeDirectory "$BREW_HOME"
    run dscl . -create "/Users/$BREW_USER" Password "*"
    run dscl . -create "/Users/$BREW_USER" IsHidden 1
fi

# 3. Create /opt/homebrew and standard subdirectories (RW brewadmin, RO everyone else).
BREW_SUBDIRS=(
    bin
    etc
    include
    lib
    sbin
    share
    var
    opt
    share/zsh
    share/zsh/site-functions
    var/homebrew
    var/homebrew/linked
    Cellar
    Caskroom
    Frameworks
)

log "Ensuring $BREW_PREFIX layout (owner ${BREW_USER}:${BREW_GROUP}, mode 0755)..."
run mkdir -p "$BREW_PREFIX"
for subdir in "${BREW_SUBDIRS[@]}"; do
    run mkdir -p "$BREW_PREFIX/$subdir"
done
# Ensure /opt/homebrew and anything already inside it is owned by brewadmin:brewadmin
# without following symlinks outside $BREW_PREFIX.
if is_dry_run; then
    run find "$BREW_PREFIX" '(' -not -user "$BREW_USER" -o -not -group "$BREW_GROUP" ')' -exec chown -h "${BREW_USER}:${BREW_GROUP}" '{}' +
else
    find "$BREW_PREFIX" \( -not -user "$BREW_USER" -o -not -group "$BREW_GROUP" \) -exec chown -h "${BREW_USER}:${BREW_GROUP}" {} +
fi
run chmod 0755 "$BREW_PREFIX"
for subdir in "${BREW_SUBDIRS[@]}"; do
    run chmod 0755 "$BREW_PREFIX/$subdir"
done
tighten_readonly_permissions "$BREW_PREFIX"

# 4. Create brewadmin's non-/Users home directory for caches, logs, config, and scripts.
log "Ensuring $BREW_HOME directories (owner ${BREW_USER}:${BREW_GROUP})..."
run mkdir -p "$BREW_HOME" "$BREW_HOME/bin" "$BREW_HOME/etc" "$BREW_HOME/cache" "$BREW_HOME/logs" "$BREW_HOME/tmp"
run chown "${BREW_USER}:${BREW_GROUP}" "$BREW_HOME" "$BREW_HOME/bin" "$BREW_HOME/etc" "$BREW_HOME/cache" "$BREW_HOME/logs" "$BREW_HOME/tmp"
# Home dir is 0750 (private to brewadmin and root/admin group access is avoided via dedicated group).
run chmod 0750 "$BREW_HOME" "$BREW_HOME/bin" "$BREW_HOME/etc" "$BREW_HOME/cache" "$BREW_HOME/logs" "$BREW_HOME/tmp"

# 5. Install brewadmin-readable copies of config, package list, helpers, and scripts.
log "Syncing scripts, config.env, and brew_packages.txt into $BREW_HOME..."
run install -o "$BREW_USER" -g "$BREW_GROUP" -m 0644 "$REPO_DIR/config.env" "$BREW_HOME/etc/config.env"
run install -o "$BREW_USER" -g "$BREW_GROUP" -m 0644 "$REPO_DIR/brew_packages.txt" "$BREW_HOME/etc/brew_packages.txt"
run install -o "$BREW_USER" -g "$BREW_GROUP" -m 0644 "$REPO_DIR/lib/common.sh" "$BREW_HOME/etc/common.sh"
run install -o "$BREW_USER" -g "$BREW_GROUP" -m 0755 "$REPO_DIR/scripts/02-install-brew.sh" "$BREW_HOME/bin/02-install-brew.sh"
run install -o "$BREW_USER" -g "$BREW_GROUP" -m 0755 "$REPO_DIR/scripts/maintain-brew.sh" "$BREW_HOME/bin/maintain-brew.sh"

log "Initialization complete."
