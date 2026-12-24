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

- `setup.sh` — Orchestrator run with `sudo`. Runs `init`, `install`, `cron` (and `casks` if `brew_casks.txt` has entries), or any explicit subset of steps (`init`, `install`, `cron`, `casks`, `nuke`).
- `config.env` — User/group/path settings, `BUILD_FROM_SOURCE=1`, cron schedule (default `17 3 * * *`), and maintenance toggles.
- `brew_packages.txt` — Editable list of Homebrew CLI formulae (comments with `#` and blank lines ignored). Use unversioned names (e.g., `python3`, `postgresql`) for Homebrew's current default stable version, or `@version` (e.g., `postgresql@16`) only when you want to pin a specific release series.
- `brew_casks.txt` — Editable list of Homebrew GUI casks installed into `/Applications` by a Mac Admin (`sudo ./setup.sh casks`).
- `lib/common.sh` — Shared logging, dry-run, package parsing, and permission helpers.
- `scripts/01-init-brewadmin.sh` — Run as root:
  - Creates a dedicated `brewadmin` group and hidden non-admin user (`UID`/`GID` in `400–499`, `UserShell /usr/bin/false`, `Password *`, `IsHidden 1`, `NFSHomeDirectory /var/brewadmin`).
  - Creates `/opt/homebrew` and standard subdirectories owned by `brewadmin:brewadmin` (`0755`).
  - Creates `/var/brewadmin/{bin,etc,cache,logs,tmp}` (`0750`) and copies `config.env`, `brew_packages.txt`, `common.sh`, `02-install-brew.sh`, and `maintain-brew.sh` there so `brewadmin` never needs access to an admin's home directory.
- `scripts/02-install-brew.sh` — Run as `brewadmin`:
  - Initializes the Homebrew git repository directly in `/opt/homebrew` (no `sudo` required).
  - Checks out the latest stable tag and runs `brew update --force --quiet`.
  - Exports `HOMEBREW_BUILD_FROM_SOURCE=1` when `BUILD_FROM_SOURCE=1` is set in `config.env`.
  - Installs any missing formulae from `brew_packages.txt`.
  - Enforces `go-w` across `/opt/homebrew` (excluding symlinks).
- `scripts/03-install-cron.sh` — Run as root:
  - Installs a marker-delimited cron block (`# BEGIN Brew_Setup` / `# END Brew_Setup`) into `brewadmin`'s crontab with explicit `SHELL=/bin/bash`, `PATH`, and `HOME=/var/brewadmin` so it works cleanly with `UserShell /usr/bin/false`.
- `scripts/04-install-casks.sh` — Run by a Mac Admin via `sudo ./setup.sh casks`:
  - Temporarily transfers `/opt/homebrew` ownership to `$SUDO_USER`, skips any cask already installed via Homebrew or already present in `/Applications` (checked via `brew info --cask --json=v2` before downloading), installs the remaining casks from `brew_casks.txt` (continuing past any single failure), and restores `brewadmin:brewadmin` + `go-w` permissions on exit (via `trap`).
- `scripts/nuke-brew.sh` — Run via `sudo ./setup.sh nuke` (asks for `YES`, or pass `--yes`):
  - Removes an existing `/opt/homebrew`, `/var/brewadmin`, `brewadmin` user/group/crontab, and Homebrew caches so you can start cleanly.
- `scripts/maintain-brew.sh` — Installed to `/var/brewadmin/bin/maintain-brew.sh`. Runs daily via cron, logs to `/var/brewadmin/logs/maintain.log` (rotates at 5 MiB), runs `brew update`, optionally syncs `brew_packages.txt` / upgrades (honoring `BUILD_FROM_SOURCE=1`) / cleans cache per `config.env`, and re-checks `go-w` permissions.

## Adding Packages Later

1. Add formulae to `brew_packages.txt` (or GUI casks to `brew_casks.txt`).
2. Sync and install them:
   ```sh
   sudo ./setup.sh init install   # CLI formulae as brewadmin
   sudo ./setup.sh casks          # GUI casks into /Applications as Mac Admin
   ```

## Replacing an Existing Homebrew Install

If the Mac already has Homebrew installed under `/opt/homebrew` by another user, preview and run `nuke` first:

```sh
./setup.sh --dry-run nuke
sudo ./setup.sh nuke
sudo ./setup.sh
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
