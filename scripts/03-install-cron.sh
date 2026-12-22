#!/usr/bin/env bash
# Step 3 (run as Mac Admin / root):
#   - Install (or update) the daily maintenance cron job as the brewadmin user.
#   - Uses marker comments so unrelated cron entries are preserved.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="${REPO_DIR:-$(cd "$SCRIPT_DIR/.." && pwd)}"

# shellcheck source=../config.env
source "$REPO_DIR/config.env"
# shellcheck source=../lib/common.sh
source "$REPO_DIR/lib/common.sh"

require_root

BEGIN_MARKER="# BEGIN Brew_Setup"
END_MARKER="# END Brew_Setup"

read -r -d '' CRON_BLOCK <<EOF || true
$BEGIN_MARKER
SHELL=/bin/bash
PATH=${BREW_PREFIX}/bin:/usr/bin:/bin:/usr/sbin:/sbin
HOME=${BREW_HOME}
${CRON_SCHEDULE} /bin/bash ${BREW_HOME}/bin/maintain-brew.sh
$END_MARKER
EOF

if is_dry_run; then
    log "Would install the following crontab block for '$BREW_USER':"
    printf '%s\n' "$CRON_BLOCK"
    exit 0
fi

if [[ ! -x "$BREW_HOME/bin/maintain-brew.sh" ]]; then
    die "Missing $BREW_HOME/bin/maintain-brew.sh; run step 1 (init) first."
fi

existing_cron="$(crontab -u "$BREW_USER" -l 2>/dev/null || true)"
filtered_cron="$(
    printf '%s\n' "$existing_cron" | awk -v begin="$BEGIN_MARKER" -v end="$END_MARKER" '
        $0 == begin { skip = 1; next }
        $0 == end   { skip = 0; next }
        !skip       { print }
    '
)"

{
    if [[ -n "$filtered_cron" ]]; then
        printf '%s\n' "$filtered_cron"
    fi
    printf '%s\n' "$CRON_BLOCK"
} | crontab -u "$BREW_USER" -

log "Installed daily cron job for '$BREW_USER' ($CRON_SCHEDULE)."
log "Verify with: sudo crontab -u $BREW_USER -l"
