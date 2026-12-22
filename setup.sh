#!/usr/bin/env bash
# Orchestrator for Brew_Setup. Run by a Mac admin with sudo:
#   sudo ./setup.sh
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export REPO_DIR
export DRY_RUN="${DRY_RUN:-0}"

# shellcheck source=config.env
source "$REPO_DIR/config.env"
# shellcheck source=lib/common.sh
source "$REPO_DIR/lib/common.sh"

usage() {
    cat <<'EOF'
Usage: sudo ./setup.sh [options] [step ...]

Sets up a hidden, non-admin "brewadmin" UNIX account that owns /opt/homebrew,
installs Homebrew and packages from brew_packages.txt as brewadmin, and creates
a daily maintenance cron job as brewadmin.

Options:
  -n, --dry-run   Print commands that would run without making changes.
  -h, --help      Show this help message.

Steps (default: all three in order):
  init            Create brewadmin user/group, /opt/homebrew, and /var/brewadmin.
  install         Run Homebrew bootstrap & brew_packages.txt install as brewadmin.
  cron            Install/update daily maintenance cron job as brewadmin.
EOF
}

STEPS=()
while [[ $# -gt 0 ]]; do
    case "$1" in
        -n|--dry-run)
            export DRY_RUN=1
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        init|install|cron)
            STEPS+=("$1")
            shift
            ;;
        *)
            printf 'Unknown option or step: %s\n\n' "$1" >&2
            usage >&2
            exit 1
            ;;
    esac
done

if [[ "$(uname -s)" != "Darwin" ]]; then
    die "setup.sh is intended for macOS (detected $(uname -s))."
fi

if [[ ${#STEPS[@]} -eq 0 ]]; then
    STEPS=(init install cron)
fi

require_root

for step in "${STEPS[@]}"; do
    printf '\n==> Step: %s\n' "$step"
    case "$step" in
        init)
            "$REPO_DIR/scripts/01-init-brewadmin.sh"
            ;;
        install)
            if is_dry_run; then
                "$REPO_DIR/scripts/02-install-brew.sh"
            else
                # Run the copy installed under /var/brewadmin/bin so brewadmin
                # never needs read access to the admin's home directory.
                sudo -u "$BREW_USER" -H /bin/bash "$BREW_HOME/bin/02-install-brew.sh"
            fi
            ;;
        cron)
            "$REPO_DIR/scripts/03-install-cron.sh"
            ;;
    esac
done

printf '\nDone.\n'
if is_dry_run; then
    printf 'Dry run only: no changes were made.\n'
else
    printf '\nUsers can add Homebrew to their shell (read-only) with:\n'
    printf '  eval "$(%s/bin/brew shellenv)"\n' "$BREW_PREFIX"
fi
