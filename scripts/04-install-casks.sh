#!/usr/bin/env bash
# Step 4 (run by a Mac Admin with sudo):
#   - Install GUI casks listed in brew_casks.txt into /Applications.
#   - Homebrew refuses to run as root and brewadmin cannot write /Applications,
#     so this temporarily transfers $BREW_PREFIX ownership to $SUDO_USER (the
#     invoking Mac Admin), runs `brew install --cask` as $SUDO_USER, and then
#     restores brewadmin:brewadmin ownership and read-only permissions on exit.
#   - Checks /Applications (using cask metadata via `brew info --cask --json=v2`)
#     before downloading anything, and skips apps that already exist outside
#     Homebrew rather than aborting the remaining casks.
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

# Return 0 if any .app bundle (or suite) belonging to $1 already exists in /Applications.
cask_app_exists() {
    local cask="$1"
    local json
    json="$(sudo -u "$ADMIN_USER" -H env HOMEBREW_NO_ANALYTICS=1 HOMEBREW_NO_AUTO_UPDATE=1 \
        "$BREW_PREFIX/bin/brew" info --cask --json=v2 "$cask" 2>/dev/null || true)"
    [[ -n "$json" ]] || return 1

    local app_name
    while IFS= read -r app_name; do
        [[ -n "$app_name" ]] || continue
        if [[ -e "/Applications/$app_name" ]]; then
            printf '%s\n' "$app_name"
            return 0
        fi
    done < <(
        /usr/bin/perl -MJSON::PP -e '
            local $/;
            my $data = eval { decode_json(<STDIN>) };
            exit 0 unless $data && ref($data->{casks}) eq "ARRAY";
            for my $c (@{ $data->{casks} }) {
                for my $art (@{ $c->{artifacts} || [] }) {
                    next unless ref($art) eq "HASH";
                    for my $key (qw(app suite)) {
                        next unless ref($art->{$key}) eq "ARRAY";
                        for my $item (@{ $art->{$key} }) {
                            if (ref($item) eq "HASH" && $item->{target}) {
                                print "$item->{target}\n";
                            } elsif (!ref($item)) {
                                print "$item\n";
                            }
                        }
                    }
                }
            }
        ' <<< "$json"
    )
    return 1
}

log "Temporarily granting $BREW_PREFIX ownership to '$ADMIN_DISPLAY' for cask installs..."
run chown -R -h "$ADMIN_USER" "$BREW_PREFIX"

log "Checking ${#casks[@]} cask(s) from $CASKS_FILE..."
failures=0
for cask in "${casks[@]}"; do
    if ! is_dry_run && sudo -u "$ADMIN_USER" -H "$BREW_PREFIX/bin/brew" list --cask --versions "$cask" >/dev/null 2>&1; then
        log "Already installed via Homebrew: $cask"
        continue
    fi
    if ! is_dry_run; then
        existing_app="$(cask_app_exists "$cask" || true)"
        if [[ -n "$existing_app" ]]; then
            log "Skipping $cask: /Applications/$existing_app already exists."
            continue
        fi
    fi
    log "Installing cask: $cask"
    if ! run sudo -u "$ADMIN_USER" -H env HOMEBREW_NO_ANALYTICS=1 HOMEBREW_NO_AUTO_UPDATE=1 "$BREW_PREFIX/bin/brew" install --cask "$cask"; then
        warn "Failed to install cask '$cask'; continuing with remaining casks."
        failures=$((failures + 1))
    fi
done

if [[ "$failures" -gt 0 ]]; then
    die "Cask setup finished with $failures failure(s)."
fi

log "Cask setup complete."
