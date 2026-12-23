#!/usr/bin/env bash
# Orchestrator for Brew_Setup. Run by a Mac admin with sudo:
#   sudo ./setup.sh
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export REPO_DIR
export DRY_RUN="${DRY_RUN:-0}"
export ASSUME_YES="${ASSUME_YES:-0}"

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
  -y, --yes       Skip confirmation prompt for the 'nuke' step.
  -h, --help      Show this help message.

Steps (default: init install cron, plus casks if brew_casks.txt is non-empty):
  init            Create brewadmin user/group, /opt/homebrew, and /var/brewadmin.
  install         Run Homebrew bootstrap & brew_packages.txt install as brewadmin.
  cron            Install/update daily maintenance cron job as brewadmin.
  casks           Install GUI casks from brew_casks.txt as the invoking Mac Admin.
  nuke            Remove existing /opt/homebrew, brewadmin, and /var/brewadmin.
EOF
}

STEPS=()
while [[ $# -gt 0 ]]; do
    case "$1" in
        -n|--dry-run)
            export DRY_RUN=1
            shift
            ;;
        -y|--yes)
            export ASSUME_YES=1
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        init|install|cron|casks|nuke)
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
    if [[ -n "$(read_packages "$REPO_DIR/brew_casks.txt")" ]]; then
        STEPS+=(casks)
    fi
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
                # Change to $BREW_HOME before switching users so brewadmin's
                # shell does not inherit an unreadable admin directory as $PWD.
                (
                    cd "$BREW_HOME"
                    sudo -u "$BREW_USER" -H /bin/bash "$BREW_HOME/bin/02-install-brew.sh"
                )
            fi
            ;;
        cron)
            "$REPO_DIR/scripts/03-install-cron.sh"
            ;;
        casks)
            "$REPO_DIR/scripts/04-install-casks.sh"
            ;;
        nuke)
            "$REPO_DIR/scripts/nuke-brew.sh"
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
