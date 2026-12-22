# Brew_Setup

Sets up a dedicated, hidden, **non-admin** UNIX account (`brewadmin`) that owns `/opt/homebrew` on macOS, installs Homebrew and a curated list of CLI formulae as `brewadmin`, and schedules a daily `cron` job as `brewadmin` to keep the Homebrew repo updated.

`/opt/homebrew` is **read-write by `brewadmin`** and **read-only (`0755`, no group/world write bits)** for every other user—including regular Mac users in the `staff` group.

## Prerequisites (Vanilla macOS Host)

1. **Internet access** — to clone this repo and download Homebrew / formulae.
2. **Mac admin account (`sudo`)** — required for the one-time `init` and `cron` steps.
3. **Xcode Command Line Tools** *(provides `git` and compilers for Homebrew — full Xcode is **not** required)*:
   ```sh
   xcode-select --install
   ```
   - *Only if full Xcode.app is installed instead of just Command Line Tools*: accept the Xcode license once:
     ```sh
     sudo xcodebuild -license accept
     ```

All other tools (`bash`, `dscl`, `dseditgroup`, `crontab`, `awk`, `find`, `install`, `stat`) are built into macOS.

## Quick Start

1. **Edit [brew_packages.txt](brew_packages.txt)** to list the formulae you want installed (one per line).
2. **Optionally edit [config.env](config.env)** to adjust the cron schedule or toggle `AUTO_UPGRADE` / `AUTO_SYNC_PACKAGES` / `AUTO_CLEANUP`.
3. **Preview changes** (no `sudo` required):
   ```sh
   ./setup.sh --dry-run
   ```
4. **Run as a Mac admin**:
   ```sh
   sudo ./setup.sh
   ```

## Files

- `setup.sh` — Orchestrator run with `sudo`. Runs `init`, `install`, and `cron` (or a subset passed as arguments, e.g., `sudo ./setup.sh init install`).
- `config.env` — User/group/path settings, cron schedule (default `17 3 * * *`), and maintenance toggles.
- `brew_packages.txt` — Editable list of Homebrew formulae (comments with `#` and blank lines ignored).
- `lib/common.sh` — Shared logging, dry-run, package parsing, and permission helpers.
- `scripts/01-init-brewadmin.sh` — Run as root:
  - Creates a dedicated `brewadmin` group and hidden non-admin user (`UID`/`GID` in `400–499`, `UserShell /usr/bin/false`, `Password *`, `IsHidden 1`, `NFSHomeDirectory /var/brewadmin`).
  - Creates `/opt/homebrew` and standard subdirectories owned by `brewadmin:brewadmin` (`0755`).
  - Creates `/var/brewadmin/{bin,etc,cache,logs,tmp}` (`0750`) and copies `config.env`, `brew_packages.txt`, `common.sh`, `02-install-brew.sh`, and `maintain-brew.sh` there so `brewadmin` never needs access to an admin's home directory.
- `scripts/02-install-brew.sh` — Run as `brewadmin`:
  - Initializes the Homebrew git repository directly in `/opt/homebrew` (no `sudo` required).
  - Checks out the latest stable tag and runs `brew update --force --quiet`.
  - Installs any missing formulae from `brew_packages.txt`.
  - Enforces `go-w` across `/opt/homebrew` (excluding symlinks).
- `scripts/03-install-cron.sh` — Run as root:
  - Installs a marker-delimited cron block (`# BEGIN Brew_Setup` / `# END Brew_Setup`) into `brewadmin`'s crontab with explicit `SHELL=/bin/bash`, `PATH`, and `HOME=/var/brewadmin` so it works cleanly with `UserShell /usr/bin/false`.
- `scripts/maintain-brew.sh` — Installed to `/var/brewadmin/bin/maintain-brew.sh`. Runs daily via cron, logs to `/var/brewadmin/logs/maintain.log` (rotates at 5 MiB), runs `brew update`, optionally syncs `brew_packages.txt` / upgrades / cleans cache per `config.env`, and re-checks `go-w` permissions.

## Adding Packages Later

1. Add formulae to `brew_packages.txt`.
2. Sync and install them as `brewadmin`:
   ```sh
   sudo ./setup.sh init install
   ```

## Notes for Regular Users

Regular users can run Homebrew-installed tools (read-only) by adding this to their `.bash_profile` / `.bashrc` (or `.zprofile`):

```sh
eval "$(/opt/homebrew/bin/brew shellenv)"
```

## Notes & Caveats

- **GUI Casks (`/Applications`)**: Because `brewadmin` is a non-admin account, it cannot write to root-owned `/Applications`. Stick to CLI formulae in `brew_packages.txt` unless you manage `/Applications` permissions separately.
- **`cron` and sleep**: macOS `cron` does not catch up on missed runs if the Mac is asleep at the scheduled time (default 3:17 AM). If you ever want catch-up-on-wake behavior, consider moving the daily job to a `launchd` LaunchDaemon in `/Library/LaunchDaemons/`.
- **Dedicated group**: Giving `brewadmin` its own primary group (instead of `staff`) ensures normal users cannot write to `/opt/homebrew` even if any tool ever creates a group-writable file. `umask 022` and `tighten_readonly_permissions` add a second layer of protection.

## Verification

```sh
# Check user/group (not in admin group, IsHidden = 1, UserShell = /usr/bin/false)
dscl . -read /Users/brewadmin UniqueID PrimaryGroupID UserShell NFSHomeDirectory IsHidden
dseditgroup -o checkmember -m brewadmin admin

# Check /opt/homebrew ownership and permissions (drwxr-xr-x brewadmin brewadmin)
ls -ld /opt/homebrew

# Check brewadmin's crontab and run maintenance manually
sudo crontab -u brewadmin -l
sudo -u brewadmin -H /bin/bash /var/brewadmin/bin/maintain-brew.sh
sudo cat /var/brewadmin/logs/maintain.log
```
