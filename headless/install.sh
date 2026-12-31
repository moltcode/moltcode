#!/bin/sh
#
# Molt headless one-shot installer (published on GitHub as install.sh).
#
#   curl -fsSL https://raw.githubusercontent.com/moltcode/moltcode/release-feeds/headless/install.sh | sh
#
# One command downloads the latest self-contained headless package for this
# machine (resolved through release/headless/latest-<os>-<arch>.json, sha256
# verified), installs it under the data dir, signs it in, and starts it as a
# service (launchd on macOS, systemd on Linux) so it survives reboots.
# Re-running upgrades in place and restarts the service.
#
# It signs in with your account (`molt-headless login`, a link you open in any
# browser and a code you type there, as the desktop signs in): the machine
# becomes one of your computers with its own Local.
#
# Options:
#   --auth-code CODE    a sealed workspace's runner code <code_id>.<secret>
#                       from an admin's device (or MOLT_AUTH_CODE, which
#                       keeps it out of the process list); enrolls through
#                       molt_auth with --auth-url and --auth-keys
#   --auth-url URL      molt_auth's edge (or MOLT_AUTH_URL)
#   --auth-keys KEYS    pinned auth token keys kid:x,... (or MOLT_AUTH_PUBLIC_KEYS)
#   --name NAME         how this computer is listed (default: hostname)
#   --no-login          install only; sign in later with molt-headless login
#   --data-dir DIR      state + install root
#                       (default: ~/.molt-headless, MOLT_HEADLESS_DATA_DIR)
#   --platform-url URL  platform base URL (default: https://platform.moltcode.com)
#   --base-url URL      release base URL (default:
#                       https://raw.githubusercontent.com/moltcode/moltcode/release-feeds/headless)
#   --no-service        install + sign in only; do not set up launchd/systemd
#   --force             reinstall even if the latest version is already present
#   --print-service     print the service definition for this OS and exit
#   -h, --help          show this help
#
# Exit code 3 from `molt-headless run` means a sealed-workspace runner was
# removed at auth, or that its data is from a version before MoltDB (the log
# has the command to run). It is terminal: the service definitions here do not
# restart on it; enroll a new code to reactivate.
set -eu

BASE_URL="${MOLT_HEADLESS_BASE_URL:-https://raw.githubusercontent.com/moltcode/moltcode/release-feeds/headless}"
DATA_DIR="${MOLT_HEADLESS_DATA_DIR:-$HOME/.molt-headless}"
AUTH_CODE="${MOLT_AUTH_CODE:-}"
AUTH_URL="${MOLT_AUTH_URL:-}"
AUTH_KEYS="${MOLT_AUTH_PUBLIC_KEYS:-}"
PLATFORM_URL="${MOLTCODE_PLATFORM_URL:-}"
MACHINE_NAME=""
LOGIN=auto
SERVICE=auto
FORCE=false
PRINT_SERVICE=false
SERVICE_LABEL="com.moltcode.headless"
SERVICE_NAME="molt-headless"

log() { printf '==> %s\n' "$*"; }
warn() { printf 'WARNING: %s\n' "$*" >&2; }
fail() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

# Self-contained so it works when piped through `curl | sh` (where $0 is the
# shell, not this file).
usage() {
  cat <<'USAGE'
Molt headless one-shot installer.

  curl -fsSL https://raw.githubusercontent.com/moltcode/moltcode/release-feeds/headless/install.sh | sh

It signs in with your account: open the printed link in any browser, sign in,
enter the printed code, and this machine is listed with your computers.

Options:
  --auth-code CODE    a sealed workspace's runner code <code_id>.<secret>
                      from an admin's device (or MOLT_AUTH_CODE, which keeps
                      it out of the process list); enrolls through molt_auth
  --auth-url URL      molt_auth's edge (or MOLT_AUTH_URL), with --auth-code
  --auth-keys KEYS    pinned auth token keys kid:x,... (or
                      MOLT_AUTH_PUBLIC_KEYS), with --auth-code
  --name NAME         how this computer is listed (default: hostname)
  --no-login          install only; sign in later with molt-headless login
  --data-dir DIR      state + install root
                      (default: ~/.molt-headless, MOLT_HEADLESS_DATA_DIR)
  --platform-url URL  platform base URL (default: https://platform.moltcode.com)
  --base-url URL      release base URL
                      (default: https://raw.githubusercontent.com/moltcode/moltcode/release-feeds/headless)
  --no-service        install + sign in only; skip launchd/systemd setup
  --force             reinstall even if the latest version is already present
  --print-service     print the service definition for this OS and exit
  -h, --help          show this help

Exit code 3 from `molt-headless run` means a sealed-workspace runner was
removed at auth, or that its data is from a version before MoltDB (the log has
the command to run). It is terminal: the installed service does not restart on
it; enroll a new code to reactivate.
USAGE
}

require_option_value() {
  [ -n "${2:-}" ] || fail "$1 requires a value"
}

while [ $# -gt 0 ]; do
  case "$1" in
    --auth-code) require_option_value "$1" "${2:-}"; AUTH_CODE="$2"; shift 2 ;;
    --auth-url) require_option_value "$1" "${2:-}"; AUTH_URL="$2"; shift 2 ;;
    --auth-keys) require_option_value "$1" "${2:-}"; AUTH_KEYS="$2"; shift 2 ;;
    --name) require_option_value "$1" "${2:-}"; MACHINE_NAME="$2"; shift 2 ;;
    --no-login) LOGIN=no; shift ;;
    --data-dir) require_option_value "$1" "${2:-}"; DATA_DIR="$2"; shift 2 ;;
    --platform-url) require_option_value "$1" "${2:-}"; PLATFORM_URL="$2"; shift 2 ;;
    --base-url) require_option_value "$1" "${2:-}"; BASE_URL="${2%/}"; shift 2 ;;
    --no-service) SERVICE=no; shift ;;
    --force) FORCE=true; shift ;;
    --print-service) PRINT_SERVICE=true; shift ;;
    -h|--help) usage; exit 0 ;;
    *) fail "unknown option: $1 (try --help)" ;;
  esac
done

# --- platform detection -----------------------------------------------------

OS="${MOLT_HEADLESS_OS:-$(uname -s | tr '[:upper:]' '[:lower:]')}"
ARCH="${MOLT_HEADLESS_ARCH:-$(uname -m)}"
case "$ARCH" in
  arm64|aarch64) ARCH=arm64 ;;
  x86_64|amd64) ARCH=amd64 ;;
esac
case "$OS-$ARCH" in
  darwin-arm64|darwin-amd64|linux-arm64|linux-amd64) ;;
  *) fail "unsupported platform: $OS-$ARCH (supported: darwin/linux, arm64/amd64)" ;;
esac

# The Linux headless package is built on Ubuntu 24.04 (glibc 2.39) and requires
# glibc 2.38 or newer; refuse older systems (such as Debian 12) before downloading.
check_linux_glibc() {
  min_major=2
  min_minor=38
  raw=""
  if command -v getconf >/dev/null 2>&1; then
    raw="$(getconf GNU_LIBC_VERSION 2>/dev/null || true)"
  fi
  if [ -z "$raw" ] && command -v ldd >/dev/null 2>&1; then
    raw="$(ldd --version 2>&1 | head -n 1 || true)"
  fi
  case "$raw" in
    *musl*)
      fail "unsupported C library: musl (molt-headless requires glibc >= ${min_major}.${min_minor})"
      ;;
  esac
  found="$(printf '%s\n' "$raw" | sed -n 's/.*[Gg][Ll][Ii][Bb][Cc][^0-9]*\([0-9][0-9]*\.[0-9][0-9]*\).*/\1/p' | head -n 1)"
  [ -z "$found" ] && found="$(printf '%s\n' "$raw" | sed -n 's/.*\([0-9][0-9]*\.[0-9][0-9]*\).*/\1/p' | head -n 1)"
  if [ -z "$found" ]; then
    return 0
  fi
  f_major="${found%%.*}"
  f_minor="${found#*.}"
  if [ "$f_major" -lt "$min_major" ] || { [ "$f_major" -eq "$min_major" ] && [ "$f_minor" -lt "$min_minor" ]; }; then
    fail "unsupported glibc version: $found (molt-headless requires glibc >= ${min_major}.${min_minor}, e.g. Ubuntu 24.04+ or Debian 13+)"
  fi
}

if [ "$OS" = linux ]; then
  check_linux_glibc
fi

HEADLESS_BIN="$DATA_DIR/current/bin/molt-headless"
WRAPPER="$DATA_DIR/bin/molt-headless-service"

compute_sha256() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | cut -d' ' -f1
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$1" | cut -d' ' -f1
  else
    fail "need sha256sum or shasum to verify the download"
  fi
}

manifest_field() {
  sed -n 's/.*"'"$1"'"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$2" | head -1
}

# --- service definitions ----------------------------------------------------

systemd_unit() {
  # $1: "system" (with User=) or "user"
  unit_user_line=""
  unit_wanted_by="default.target"
  if [ "$1" = system ]; then
    unit_user_line="User=$(id -un)
Environment=HOME=$HOME
"
    unit_wanted_by="multi-user.target"
  fi
  cat <<UNIT
[Unit]
Description=Molt headless
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
${unit_user_line}ExecStart=$DATA_DIR/current/bin/molt-headless run --data-dir $DATA_DIR
Restart=always
RestartSec=5
# 3 = removed at auth (terminal until re-enrolled or signed in again).
RestartPreventExitStatus=3
TimeoutStopSec=90
KillMode=mixed
# systemd's default (stop) ends the whole service, backend and every session,
# when the kernel kills any one process in it for memory. An agent's runaway
# test is such a process: let the kernel take it and keep the service up.
OOMPolicy=continue

[Install]
WantedBy=$unit_wanted_by
UNIT
}

launchd_plist() {
  cat <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$SERVICE_LABEL</string>
  <key>ProgramArguments</key>
  <array><string>$WRAPPER</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key>
  <dict><key>SuccessfulExit</key><false/></dict>
  <key>ThrottleInterval</key><integer>10</integer>
  <key>StandardOutPath</key><string>$DATA_DIR/logs/service.log</string>
  <key>StandardErrorPath</key><string>$DATA_DIR/logs/service.log</string>
</dict>
</plist>
PLIST
}

# launchd's KeepAlive cannot exempt specific exit codes, so a wrapper maps
# exit code 3 (removed at auth, unsupported legacy enrollment, data from before
# MoltDB) to a successful exit, which SuccessfulExit=false does not restart.
launchd_wrapper() {
  cat <<WRAPPER
#!/bin/sh
"$DATA_DIR/current/bin/molt-headless" run --data-dir "$DATA_DIR"
code=\$?
case "\$code" in
  3)
    echo "molt-headless exited with terminal status \$code; not restarting (the lines above say what to do, then restart the service)" >&2
    exit 0
    ;;
esac
exit "\$code"
WRAPPER
}

if [ "$PRINT_SERVICE" = true ]; then
  if [ "$OS" = darwin ]; then
    launchd_plist
  else
    systemd_unit system
  fi
  exit 0
fi

# --- download + install -----------------------------------------------------

command -v curl >/dev/null 2>&1 || fail "curl is required"
command -v tar >/dev/null 2>&1 || fail "tar is required"

TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/molt-headless-install.XXXXXX")"
STAGING=""
trap 'rm -rf "$TMP_DIR" ${STAGING:+"$STAGING"}' EXIT INT TERM

MANIFEST_URL="$BASE_URL/latest-$OS-$ARCH.json"
log "Resolving latest headless build: $MANIFEST_URL"
curl -fsSL --retry 3 -o "$TMP_DIR/manifest.json" "$MANIFEST_URL" \
  || fail "could not fetch $MANIFEST_URL (no published build for $OS-$ARCH?)"

VERSION="$(manifest_field version "$TMP_DIR/manifest.json")"
TARBALL_URL="$(manifest_field url "$TMP_DIR/manifest.json")"
SHA256="$(manifest_field sha256 "$TMP_DIR/manifest.json")"
[ -n "$VERSION" ] && [ -n "$TARBALL_URL" ] && [ -n "$SHA256" ] \
  || fail "manifest at $MANIFEST_URL is missing version/url/sha256"

PKG_NAME="molt-headless-$VERSION-$OS-$ARCH"

# Moves the unpacked package under versions/ and makes it the one that runs. A
# runner that updates, or goes back from an update, may be changing the same
# folder and link at this moment, so the binary does it under the lock the
# runner takes. A binary from before that lock answers 2 (unknown command).
# When the installed one does too, no runner here takes the lock.
#
# A folder that is there is never changed: a backend may still run from it,
# also when `current` has moved on. 1.0.592's use-package replaces one that
# `current` does not name, and without use-package nothing keeps two installs
# apart. So the package gets a name no other install ever has. Later versions
# make it <package>, -r2, -r3 and on under the lock.
use_package() {
  pkg="$PKG_NAME-r$(date -u +%Y%m%d%H%M%S)$$"
  mv "$TMP_DIR/extract/$PKG_NAME" "$STAGING/$pkg"
  for bin in "$STAGING/$pkg/bin/molt-headless" "$HEADLESS_BIN"; do
    [ -x "$bin" ] || continue
    code=0
    "$bin" use-package --data-dir "$DATA_DIR" "$STAGING/$pkg" >"$TMP_DIR/use-package.log" 2>&1 || code=$?
    case "$code" in
      0) return ;;
      2) ;;
      *) fail "could not switch to $PKG_NAME: $(tail -n 1 "$TMP_DIR/use-package.log")" ;;
    esac
  done
  mv "$STAGING/$pkg" "$DATA_DIR/versions/$pkg"
  ln -sfn "versions/$pkg" "$DATA_DIR/current"
}

installed_pkg=""
if [ -L "$DATA_DIR/current" ]; then
  installed_pkg="$(basename "$(readlink "$DATA_DIR/current")")"
fi

# <package>, or <package>-r and a number.
if [ "$FORCE" = false ] && [ "${installed_pkg%%-r[0-9]*}" = "$PKG_NAME" ] && [ -x "$HEADLESS_BIN" ]; then
  log "Latest version $VERSION already installed at $DATA_DIR/versions/$installed_pkg"
else
  log "Downloading $PKG_NAME ($TARBALL_URL)"
  curl -fSL --retry 3 --progress-bar -o "$TMP_DIR/$PKG_NAME.tar.gz" "$TARBALL_URL"

  actual_sha="$(compute_sha256 "$TMP_DIR/$PKG_NAME.tar.gz")"
  [ "$actual_sha" = "$SHA256" ] \
    || fail "sha256 mismatch for $PKG_NAME.tar.gz (expected $SHA256, got $actual_sha)"
  log "Checksum verified ($SHA256)"

  log "Installing under $DATA_DIR/versions"
  mkdir -p "$TMP_DIR/extract" "$DATA_DIR/versions"
  tar -xzf "$TMP_DIR/$PKG_NAME.tar.gz" -C "$TMP_DIR/extract"
  [ -x "$TMP_DIR/extract/$PKG_NAME/bin/molt-headless" ] \
    || fail "tarball did not contain $PKG_NAME/bin/molt-headless"
  # Next to the installed packages, so that moving it there is a rename, and in
  # a folder nobody else has: a runner may be unpacking the same package, and an
  # installer that was killed may have left its own.
  STAGING="$(mktemp -d "$DATA_DIR/versions/.installing.XXXXXX")"
  use_package
fi

# Best-effort CLI convenience; the service uses the absolute path either way.
if mkdir -p "$HOME/.local/bin" 2>/dev/null \
  && ln -sfn "$DATA_DIR/current/bin/molt-headless" "$HOME/.local/bin/molt-headless" 2>/dev/null; then
  case ":${PATH}:" in
    *":$HOME/.local/bin:"*) ;;
    *) warn "$HOME/.local/bin is not on PATH; use $HEADLESS_BIN directly" ;;
  esac
fi

# --- enrollment -------------------------------------------------------------

if [ -n "$AUTH_CODE" ]; then
  [ -n "$AUTH_URL" ] || fail "--auth-code needs --auth-url (molt_auth's edge)"
  [ -n "$AUTH_KEYS" ] || fail "--auth-code needs --auth-keys (the pinned auth token keys)"
  log "Enrolling through molt_auth ($AUTH_URL)"
  # The code goes in the environment, never in the binary's argv.
  set -- enroll --auth-url "$AUTH_URL" --auth-keys "$AUTH_KEYS" --data-dir "$DATA_DIR"
  [ -n "$PLATFORM_URL" ] && set -- "$@" --platform-url "$PLATFORM_URL"
  MOLT_AUTH_CODE="$AUTH_CODE" "$HEADLESS_BIN" "$@"
elif [ -f "$DATA_DIR/headless.json" ]; then
  log "Already set up; keeping the existing sign-in"
elif [ "$LOGIN" = no ]; then
  log "Skipping sign-in (--no-login)"
else
  # Link and code: prints a URL and a code, then waits for sign-in.
  log "Signing in with your account${PLATFORM_URL:+ ($PLATFORM_URL)}"
  set -- login --data-dir "$DATA_DIR"
  [ -n "$PLATFORM_URL" ] && set -- "$@" --platform-url "$PLATFORM_URL"
  [ -n "$MACHINE_NAME" ] && set -- "$@" --name "$MACHINE_NAME"
  "$HEADLESS_BIN" "$@" || warn "sign-in did not finish; run: $HEADLESS_BIN login --data-dir $DATA_DIR"
fi

ENROLLED=false
[ -f "$DATA_DIR/headless.json" ] && ENROLLED=true

# --- service setup ----------------------------------------------------------

install_service_darwin() {
  mkdir -p "$DATA_DIR/bin" "$DATA_DIR/logs"
  launchd_wrapper > "$WRAPPER"
  chmod 755 "$WRAPPER"

  if [ "$(id -u)" = 0 ]; then
    plist="/Library/LaunchDaemons/$SERVICE_LABEL.plist"
    domain="system"
  else
    plist="$HOME/Library/LaunchAgents/$SERVICE_LABEL.plist"
    domain="gui/$(id -u)"
  fi
  mkdir -p "$(dirname "$plist")"
  launchd_plist > "$plist"

  launchctl bootout "$domain/$SERVICE_LABEL" 2>/dev/null || true
  if launchctl bootstrap "$domain" "$plist" 2>/dev/null; then
    log "launchd service started ($domain/$SERVICE_LABEL)"
  elif launchctl load -w "$plist" 2>/dev/null; then
    log "launchd service started via legacy load ($SERVICE_LABEL)"
  else
    warn "could not start the launchd service automatically; start it with:"
    warn "  launchctl bootstrap $domain $plist"
    return 0
  fi
  log "Logs: $DATA_DIR/logs/service.log"
}

install_service_linux() {
  command -v systemctl >/dev/null 2>&1 || {
    warn "systemd not found; start molt-headless manually: $HEADLESS_BIN run --data-dir $DATA_DIR"
    return 0
  }

  SUDO=""
  if [ "$(id -u)" != 0 ]; then
    if command -v sudo >/dev/null 2>&1 && { sudo -n true 2>/dev/null || [ -e /dev/tty ]; }; then
      SUDO="sudo"
    else
      install_service_linux_user
      return 0
    fi
  fi

  unit_path="/etc/systemd/system/$SERVICE_NAME.service"
  systemd_unit system > "$TMP_DIR/$SERVICE_NAME.service"
  $SUDO cp "$TMP_DIR/$SERVICE_NAME.service" "$unit_path"
  $SUDO systemctl daemon-reload
  $SUDO systemctl enable "$SERVICE_NAME" >/dev/null 2>&1 || true
  $SUDO systemctl restart "$SERVICE_NAME"
  log "systemd service started ($SERVICE_NAME.service, unit: $unit_path)"
  log "Logs: journalctl -u $SERVICE_NAME -f"
}

install_service_linux_user() {
  if ! systemctl --user daemon-reload >/dev/null 2>&1; then
    warn "no root/sudo and no systemd user session; start molt-headless manually:"
    warn "  $HEADLESS_BIN run --data-dir $DATA_DIR"
    return 0
  fi
  unit_dir="$HOME/.config/systemd/user"
  mkdir -p "$unit_dir"
  systemd_unit user > "$unit_dir/$SERVICE_NAME.service"
  systemctl --user daemon-reload
  systemctl --user enable "$SERVICE_NAME" >/dev/null 2>&1 || true
  systemctl --user restart "$SERVICE_NAME"
  log "systemd user service started ($SERVICE_NAME.service)"
  if command -v loginctl >/dev/null 2>&1 && ! loginctl enable-linger "$(id -un)" 2>/dev/null; then
    warn "could not enable lingering; molt-headless stops when you log out (fix: sudo loginctl enable-linger $(id -un))"
  fi
  log "Logs: journalctl --user -u $SERVICE_NAME -f"
}

if [ "$SERVICE" = no ]; then
  log "Skipping service setup (--no-service)"
elif [ "$ENROLLED" = false ]; then
  warn "not signed in yet, so no service was installed"
else
  if [ "$OS" = darwin ]; then
    install_service_darwin
  else
    install_service_linux
  fi
fi

# --- summary ----------------------------------------------------------------

echo ""
log "molt-headless $VERSION installed ($OS-$ARCH)"
echo "    Package: $DATA_DIR/current"
echo "    Status:  $HEADLESS_BIN status --data-dir $DATA_DIR"
if [ "$ENROLLED" = false ]; then
  echo ""
  echo "    Next: sign in with your account, then rerun this installer:"
  echo "      $HEADLESS_BIN login --data-dir $DATA_DIR"
fi
