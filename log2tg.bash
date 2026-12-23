#!/usr/bin/env bash
# log2tg v1.0.1 - https://github.com/zharfanug/log2tg
# SPDX-License-Identifier: GPL-3.0-or-later

TOOL_NAME=log2tg
TOOL_REPO=zharfanug/log2tg
TOOL_VERSION=1.0.1

# Logging and colors.

# Copy log lines to LOG_FILE when LOG_TO_FILE=true (units of the old diskmon
# set both). No default file: a fixed name in /tmp could be a planted link.
LOG_FILE=${LOG_FILE:-}
LOG_TO_FILE=${LOG_TO_FILE:-false}

# shellcheck disable=SC2034
if [ -t 2 ]; then
  ESC=$(printf '\033')
  R="${ESC}[1;31m"
  G="${ESC}[1;32m"
  Y="${ESC}[1;33m"
  B="${ESC}[1;34m"
  DIM="${ESC}[2m"
  C0="${ESC}[0m"
else
  R='' G='' Y='' B='' DIM='' C0=''
fi

log_format() {
  _zn_level=$1
  shift
  _zn_ts=$(date '+%Y-%m-%d %H:%M:%S %z')
  _zn_msg="$_zn_ts - $_zn_level : $*"

  case $_zn_level in
    WARN)  printf '%s\n' "$_zn_ts - ${Y}WARN${C0} : $*" >&2 ;;
    ERROR) printf '%s\n' "$_zn_ts - ${R}ERROR${C0} : $*" >&2 ;;
    *)     printf '%s\n' "$_zn_msg" ;;
  esac

  if [ "$LOG_TO_FILE" = "true" ] && [ -n "$LOG_FILE" ]; then
    printf '%s\n' "$_zn_msg" >>"$LOG_FILE"
  fi
}

log()       { log_format INFO "$@"; }
log_warn()  { log_format WARN "$@"; }
log_error() { log_format ERROR "$@"; }

die() {
  log_error "$@"
  exit 1
}

# Dependency guards.

require_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "Required command not found: $1"
}

require_cmd_list() {
  for _zn_cmd do
    require_cmd "$_zn_cmd"
  done
}

is_root() {
  [ "$(id -u)" -eq 0 ]
}

# Downloading release assets and verifying checksums.

# Where release assets come from. ZN_DL_BASE may point to a URL or to a local
# directory holding the same files (offline install).
zn_asset_base() {
  printf '%s\n' "${ZN_DL_BASE:-https://github.com/${TOOL_REPO}/releases/latest/download}"
}

# download URL OUTPUT: curl, falling back to wget. Returns non-zero on failure.
download() {
  _zn_url=$1
  _zn_out=$2

  if command -v curl >/dev/null 2>&1; then
    curl -fsSL --connect-timeout 5 --max-time 60 -o "$_zn_out" "$_zn_url"
  elif command -v wget >/dev/null 2>&1; then
    wget -qO "$_zn_out" --timeout=10 --tries=1 "$_zn_url"
  else
    log_error "Neither curl nor wget is available, please install one of them"
    return 1
  fi
}

# fetch_asset NAME OUTPUT: get one release asset from zn_asset_base.
fetch_asset() {
  _zn_base=$(zn_asset_base)
  if [ -d "$_zn_base" ]; then
    cp "$_zn_base/$1" "$2" 2>/dev/null
  else
    download "$_zn_base/$1" "$2"
  fi
}

# sha256_of FILE: prints the hash, or nothing if no sha256 tool exists.
sha256_of() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$1" | awk '{print $1}'
  elif command -v sha256 >/dev/null 2>&1; then
    sha256 -q "$1"
  fi
}

# verify_sha256 FILE HASH_FILE: 0 = verified or skipped (with warning),
# 1 = mismatch.
verify_sha256() {
  _zn_expected=$(awk '{print $1; exit}' "$2" 2>/dev/null)
  if [ -z "$_zn_expected" ]; then
    log_warn "Checksum file is empty, checksum NOT verified"
    return 0
  fi

  _zn_actual=$(sha256_of "$1")
  if [ -z "$_zn_actual" ]; then
    log_warn "No sha256 tool found (sha256sum/shasum/sha256), checksum NOT verified"
    return 0
  fi

  if [ "$_zn_expected" != "$_zn_actual" ]; then
    log_error "Checksum mismatch for ${1##*/} (expected $_zn_expected, got $_zn_actual)"
    return 1
  fi

  log "Checksum verified"
}

# Installing a tool: /opt/<tool> as root, ~/.local/<tool> otherwise.

zn_default_prefix() {
  if is_root; then
    printf '%s\n' "/opt/$TOOL_NAME"
  else
    printf '%s\n' "$HOME/.local/$TOOL_NAME"
  fi
}

# bash build if bash exists, POSIX sh build otherwise.
zn_variant() {
  if command -v bash >/dev/null 2>&1; then
    printf 'bash\n'
  else
    printf 'sh\n'
  fi
}

# zn_realdir DIR: physical path (symlinks and trailing slashes resolved),
# empty if DIR doesn't exist.
zn_realdir() {
  (cd "$1" 2>/dev/null && pwd -P)
}

# zn_path_hint BIN_DIR: warn only when typing the tool's name would NOT run
# the copy in BIN_DIR: either BIN_DIR isn't in PATH, or another copy of the
# tool comes earlier in PATH.
zn_path_hint() {
  _zn_bin=$1
  _zn_want=$(zn_realdir "$_zn_bin")
  _zn_first=
  _zn_first_dir=
  _zn_in_path=

  _zn_old_ifs=$IFS
  IFS=:
  set -f
  for _zn_d in $PATH; do
    [ -n "$_zn_d" ] || continue
    _zn_real=$(zn_realdir "$_zn_d")
    [ -n "$_zn_real" ] || continue
    if [ -z "$_zn_first" ] && [ -f "$_zn_d/$TOOL_NAME" ] && [ -x "$_zn_d/$TOOL_NAME" ]; then
      _zn_first=$_zn_d/$TOOL_NAME
      _zn_first_dir=$_zn_real
    fi
    [ "$_zn_real" = "$_zn_want" ] && _zn_in_path=1
  done
  set +f
  IFS=$_zn_old_ifs

  if [ -n "$_zn_in_path" ]; then
    [ "$_zn_first_dir" = "$_zn_want" ] && return 0
    log_warn "$_zn_first comes earlier in your PATH, so '$TOOL_NAME' runs that copy, not $_zn_bin/$TOOL_NAME"
    log_warn "Move $_zn_bin before $(dirname "$_zn_first") in PATH, or remove the other copy"
    return 0
  fi

  if [ -f "$HOME/.bashrc" ]; then
    # shellcheck disable=SC2088
    _zn_rc="~/.bashrc"
  else
    # shellcheck disable=SC2088
    _zn_rc="~/.profile"
  fi

  log_warn "$_zn_bin is not in your PATH. Add it with:"
  # shellcheck disable=SC2016
  printf '\n  echo '\''export PATH="%s:$PATH"'\'' >> %s\n\n' "$_zn_bin" "$_zn_rc" >&2
  log_warn "Then open a new shell. Install as root to get a /usr/local/bin/$TOOL_NAME link for all users instead."
  if [ -n "$_zn_first" ]; then
    log_warn "Until then, '$TOOL_NAME' runs $_zn_first"
  fi
}

# zn_install_files [PREFIX]: download, verify and swap in the latest release,
# and (as root) link it. The part of an install an old copy runs during -U,
# so keep it small and stable. Everything else belongs in zn_post_update.
zn_install_files() {
  _zn_prefix=${1:-$(zn_default_prefix)}
  _zn_variant=$(zn_variant)
  _zn_asset="$TOOL_NAME.$_zn_variant"
  _zn_bin_dir="$_zn_prefix/bin"
  _zn_target="$_zn_bin_dir/$TOOL_NAME"

  _zn_tmp=$(mktemp -d 2>/dev/null) || die "Could not create a temporary directory"
  # shellcheck disable=SC2064
  trap "rm -rf '$_zn_tmp'" EXIT INT TERM

  log "Downloading $_zn_asset from $(zn_asset_base)"
  fetch_asset "$_zn_asset" "$_zn_tmp/$_zn_asset" || die "Failed to download $_zn_asset"

  if fetch_asset "$_zn_asset.sha256" "$_zn_tmp/$_zn_asset.sha256"; then
    verify_sha256 "$_zn_tmp/$_zn_asset" "$_zn_tmp/$_zn_asset.sha256" || die "Aborting install, nothing was changed"
  else
    log_warn "Could not get $_zn_asset.sha256, checksum NOT verified"
  fi

  mkdir -p "$_zn_bin_dir" || die "Could not create $_zn_bin_dir"
  if is_root; then
    # Explicit modes: a hardened umask (e.g. 027) would otherwise leave
    # these 750 and block other users from running the tool.
    chmod 755 "$_zn_prefix" "$_zn_bin_dir" || die "Could not set permissions on $_zn_prefix"
  fi

  # Copy beside the target, then rename: replaces atomically, even while
  # the old copy is running (self-update).
  cp "$_zn_tmp/$_zn_asset" "$_zn_target.new" || die "Could not write to $_zn_bin_dir"
  chmod 755 "$_zn_target.new"
  mv -f "$_zn_target.new" "$_zn_target" || die "Could not install $_zn_target"
  log "Installed $_zn_target ($_zn_variant build)"

  if is_root; then
    ln -sf "$_zn_target" "/usr/local/bin/$TOOL_NAME" || die "Could not link /usr/local/bin/$TOOL_NAME"
    log "Linked /usr/local/bin/$TOOL_NAME"
  fi

  rm -rf "$_zn_tmp"
  trap - EXIT INT TERM
}

# zn_install: fresh install from install.sh (always the newest code). The
# installed copy then runs its own setup (tool_post_install), if it has any.
zn_install() {
  zn_install_files
  _zn_bin="$(zn_default_prefix)/bin/$TOOL_NAME"
  "$_zn_bin" --post-install || die "Setup failed, fix the problem and run: $_zn_bin --post-install"
  is_root || zn_path_hint "$(zn_default_prefix)/bin"
}

# Self-update (-U).

# zn_ver_gt A B: true if version A is newer than B (X.Y.Z, optional "v").
zn_ver_gt() {
  awk -v a="${1#v}" -v b="${2#v}" 'BEGIN {
    na = split(a, x, "."); nb = split(b, y, ".")
    n = na > nb ? na : nb
    for (i = 1; i <= n; i++) {
      if (x[i] + 0 > y[i] + 0) exit 0
      if (x[i] + 0 < y[i] + 0) exit 1
    }
    exit 1
  }'
}

zn_latest_version() {
  _zn_vf=$(mktemp 2>/dev/null) || return 1
  if fetch_asset VERSION "$_zn_vf"; then
    tr -d ' \r\n' <"$_zn_vf"
    rm -f "$_zn_vf"
  else
    rm -f "$_zn_vf"
    return 1
  fi
}

zn_self_update() {
  _zn_self=$(readlink -f "$0" 2>/dev/null) || _zn_self=$0
  _zn_prefix=${_zn_self%/bin/*}

  if [ "$_zn_self" != "$_zn_prefix/bin/$TOOL_NAME" ]; then
    die "$_zn_self is not an installed copy, use the install script instead"
  fi

  if [ ! -w "$_zn_prefix/bin" ]; then
    case $_zn_prefix in
      /opt/*) die "No write access to $_zn_prefix/bin, run as root: sudo $TOOL_NAME -U" ;;
      *) die "No write access to $_zn_prefix/bin, run -U as the user who installed it" ;;
    esac
  fi

  _zn_latest=$(zn_latest_version) || die "Could not get the latest version"
  case $_zn_latest in
    ''|*[!0-9.]*|.*|*.|*..*) die "Got an invalid latest version ('$(printf '%.40s' "$_zn_latest")'), check your network or proxy" ;;
  esac

  if ! zn_ver_gt "$_zn_latest" "$TOOL_VERSION"; then
    log "$TOOL_NAME v$TOOL_VERSION is up to date"
    return 0
  fi

  log "Updating $TOOL_NAME v$TOOL_VERSION -> v$_zn_latest"
  zn_install_files "$_zn_prefix"

  _zn_new="$_zn_prefix/bin/$TOOL_NAME"
  _zn_now=$("$_zn_new" -v 2>/dev/null)
  if [ "$_zn_now" != "$TOOL_NAME v$_zn_latest" ]; then
    die "Update finished but the installed copy reports '${_zn_now:-nothing}', expected v$_zn_latest"
  fi

  # Hand over: the rest of the update runs in the NEW version's code.
  exec "$_zn_new" --post-update "$TOOL_VERSION"
}

# zn_post_update OLD_VERSION: runs in the new copy right after -U swapped it
# in. Tools can define tool_post_update OLD_VERSION for config migrations,
# service restarts, cleanup.
zn_post_update() {
  _zn_old=$1
  [ -n "$_zn_old" ] || die "--post-update needs the previous version"

  _zn_self=$(readlink -f "$0" 2>/dev/null) || _zn_self=$0
  _zn_prefix=${_zn_self%/bin/*}

  if command -v tool_post_update >/dev/null 2>&1; then
    tool_post_update "$_zn_old" \
      || die "Post-update step failed, fix the problem and run: $TOOL_NAME --post-update $_zn_old"
  fi

  is_root || zn_path_hint "$_zn_prefix/bin"
  log "Updated to v$TOOL_VERSION"
}

# zn_post_install: runs in the installed copy right after install.sh put it
# in place. Tools can define tool_post_install for setup (settings files,
# hooks outside $PREFIX).
zn_post_install() {
  if command -v tool_post_install >/dev/null 2>&1; then
    tool_post_install
  fi
}

# Options every tool shares. Each tool defines show_help and calls
# zn_common_opt "$@" before parsing its own arguments.

zn_help_common() {
  cat <<EOF
  -U            Update to the latest release
  -v, --version Show version
  -h, --help    Show this help
EOF
}

zn_common_opt() {
  case $1 in
    -h|--help)
      show_help
      exit 0
      ;;
    -v|--version)
      printf '%s v%s\n' "$TOOL_NAME" "$TOOL_VERSION"
      exit 0
      ;;
    -U)
      zn_self_update
      exit $?
      ;;
    --post-install)
      # Internal, not in help: run by install.sh after installing.
      zn_post_install
      exit $?
      ;;
    --post-update)
      # Internal, not in help: run by the previous version after -U.
      zn_post_update "$2"
      exit $?
      ;;
  esac
}

# Shell side of tools with a Python part (lib/py/*.py + data/<tool>/py/*.py,
# embedded by ./build as the function zn_py_exec, which execs python3 on it).

# zn_require_python: python3 >= 3.7 or die with how to install it.
zn_require_python() {
  if command -v python3 >/dev/null 2>&1; then
    python3 -c 'import sys; sys.exit(sys.version_info < (3, 7))' 2>/dev/null && return 0
    die "$TOOL_NAME needs Python 3.7 or newer, found $(python3 -V 2>&1)"
  fi
  if command -v apt-get >/dev/null 2>&1; then _zn_hint="apt-get install python3"
  elif command -v apk >/dev/null 2>&1; then _zn_hint="apk add python3"
  elif command -v dnf >/dev/null 2>&1; then _zn_hint="dnf install python3"
  elif command -v yum >/dev/null 2>&1; then _zn_hint="yum install python3"
  elif command -v zypper >/dev/null 2>&1; then _zn_hint="zypper install python3"
  elif command -v pacman >/dev/null 2>&1; then _zn_hint="pacman -S python"
  else _zn_hint="your package manager"
  fi
  die "$TOOL_NAME needs python3 (3.7 or newer). Install it with: $_zn_hint"
}

# The Python part, run as: python3 - ARGS (script on stdin).
# -I: ignore PYTHON* variables, user site-packages and the current folder.
zn_py_exec() {
  exec python3 -I -u - "$@" <<'ZN_PY_EOF'
# log2tg v1.0.1 - https://github.com/zharfanug/log2tg
# SPDX-License-Identifier: GPL-3.0-or-later

import errno
import fcntl
import glob
import http.client
import json
import os
import re
import signal
import socket
import stat
import sys
import time
import urllib.error
import urllib.parse
import urllib.request


# Shared Python (standard library only, Python 3.7+): logging, state files,
# stop signals. Concatenated with the other lib/py/*.py files and the tool's
# own data/<tool>/py/*.py into one script, embedded in the shell builds.

# Strings never to print (tokens). Every log line is scrubbed.
ZN_SECRETS = []

def zn_log(level, msg):
    msg = str(msg)
    for s in ZN_SECRETS:
        if s:
            msg = msg.replace(s, '***')
    ts = time.strftime('%Y-%m-%d %H:%M:%S %z')
    out = sys.stdout if level == 'INFO' else sys.stderr
    out.write('%s - %s : %s\n' % (ts, level, msg))
    out.flush()

def log(msg):
    zn_log('INFO', msg)

def log_warn(msg):
    zn_log('WARN', msg)

def log_error(msg):
    zn_log('ERROR', msg)

class ZnFatal(Exception):
    """A problem the user must fix: printed without a traceback, exit 1."""

def zn_read_json(path):
    try:
        with open(path, 'r', encoding='utf-8') as fh:
            return json.load(fh)
    except FileNotFoundError:
        return None
    except (OSError, ValueError) as exc:
        log_warn('Ignoring unreadable state file %s: %s' % (path, exc))
        return None

def zn_write_json(path, obj):
    """Replace path atomically (write beside it, fsync, rename), mode 600."""
    tmp = '%s.tmp' % path
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    try:
        with os.fdopen(fd, 'w', encoding='utf-8') as fh:
            json.dump(obj, fh, separators=(',', ':'))
            fh.flush()
            os.fsync(fh.fileno())
    except BaseException:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise
    os.rename(tmp, path)

def zn_lock(path):
    """Hold an exclusive lock on path for the life of the process, or None
    if another process holds it."""
    fd = os.open(path, os.O_WRONLY | os.O_CREAT, 0o600)
    try:
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError as exc:
        os.close(fd)
        if exc.errno in (errno.EAGAIN, errno.EACCES, errno.EWOULDBLOCK):
            return None
        raise
    return fd

class ZnStop:
    """Set by SIGTERM, SIGINT or SIGHUP; the main loop checks it."""

    def __init__(self):
        self.requested = False
        for sig in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP):
            signal.signal(sig, self._handle)

    def _handle(self, signum, frame):
        self.requested = True

    def sleep(self, seconds):
        """Sleep, waking early (within 0.2 s) when a stop is requested."""
        end = time.monotonic() + seconds
        while not self.requested:
            left = end - time.monotonic()
            if left <= 0:
                break
            time.sleep(min(left, 0.2))

def zn_interval(text):
    """'30', '30s', '5m', '2h', '1d' -> seconds. ValueError if invalid."""
    text = str(text).strip()
    units = {'s': 1, 'm': 60, 'h': 3600, 'd': 86400}
    mult = 1
    if text and text[-1] in units:
        mult = units[text[-1]]
        text = text[:-1]
    if not text or any(c not in '0123456789' for c in text):
        raise ValueError('invalid interval')
    return int(text) * mult


# Follow log files by name, reliably:
# - a file is tracked by identity (device + inode), not by path, so a rename
#   (rotation) is noticed: what is left in the old file is read to the end
#   before the new file at the same path is read from its start;
# - truncation or rewrite in place (copytruncate) is noticed by size and by
#   a fingerprint of the first bytes, and reading restarts from 0;
# - the glob pattern is re-checked on every poll; files that appear while
#   running are read from their start;
# - positions can be saved and resumed, including the rest of a file that
#   was rotated while the process was stopped.

ZN_HEAD = 64            # bytes fingerprinted at the start of each file
ZN_READ_BUDGET = 1 << 20  # max bytes read per file per poll
ZN_MAX_LINE = 1 << 16   # a longer "line" without newline is cut here

class _ZnFile:
    __slots__ = ('path', 'fd', 'dev', 'ino', 'pos', 'buf', 'head')

    def __init__(self, path, fd, dev, ino):
        self.path = path
        self.fd = fd
        self.dev = dev
        self.ino = ino
        self.pos = 0       # offset just past the last line handed out
        self.buf = b''     # bytes read after pos (an unfinished line)
        self.head = b''    # first bytes of the file, up to ZN_HEAD

class ZnTailer:
    def __init__(self, pattern, saved=None):
        """saved: what positions() returned in a previous run, or None for
        a first start (then existing files are followed from their end)."""
        self.pattern = pattern
        self.files = {}   # (dev, ino) -> _ZnFile
        self.more = False  # a read stopped at the budget: poll again soon
        self._resume = saved
        self._started = False

    # ---- public

    def poll(self):
        """Return new complete lines as a list of (path, bytes)."""
        self.more = False
        out = []
        found = self._glob()

        if not self._started:
            self._started = True
            out.extend(self._start(found))
        else:
            # Files gone from the pattern (rotated away or deleted): finish
            # them first, so their last lines come before the new file's.
            for key in [k for k in self.files if k not in found]:
                out.extend(self._finish(self.files.pop(key)))
            for key, (path, st) in found.items():
                f = self.files.get(key)
                if f is not None:
                    f.path = path  # renamed within the pattern
                    continue
                f = self._open(path, st, 0)
                if f is not None:
                    log('Following %s' % path)
                    self.files[key] = f

        for f in list(self.files.values()):
            out.extend(self._read(f))
        return out

    def positions(self):
        return {
            'time': time.time(),
            'files': [
                {'path': f.path, 'dev': f.dev, 'ino': f.ino, 'pos': f.pos,
                 'head': f.head.hex()}
                for f in self.files.values()
            ],
        }

    def close(self):
        for f in self.files.values():
            try:
                os.close(f.fd)
            except OSError:
                pass
        self.files = {}

    # ---- internals

    def _glob(self):
        found = {}
        for path in sorted(glob.glob(self.pattern)):
            try:
                st = os.stat(path)
            except OSError:
                continue
            if stat.S_ISREG(st.st_mode):
                found.setdefault((st.st_dev, st.st_ino), (path, st))
        return found

    def _start(self, found):
        """First poll: resume saved positions, or start at the end."""
        saved = self._resume
        self._resume = None
        out = []
        if saved is None:
            for key, (path, st) in found.items():
                f = self._open(path, st, st.st_size)
                if f is not None:
                    self.files[key] = f
            if self.files:
                log('Following %s (new lines only)' % ', '.join(
                    f.path for f in self.files.values()))
            return out

        since = saved.get('time') or 0
        by_key = {}
        for s in saved.get('files') or []:
            try:
                by_key[(int(s['dev']), int(s['ino']))] = s
            except (KeyError, TypeError, ValueError):
                continue

        # Saved files no longer under the pattern: rotated while stopped.
        # Read the rest of them first, if they can still be found.
        for key, s in by_key.items():
            if key in found:
                continue
            old = self._find_inode(s.get('path') or '', key)
            if old is None:
                log_warn('%s was rotated or removed while stopped; lines written '
                         'to it after the last run could not be read' % s.get('path'))
                continue
            path, st = old
            f = self._open(path, st, int(s.get('pos') or 0), s.get('head'))
            if f is not None:
                log('Reading the rest of %s (rotated while stopped)' % path)
                out.extend(self._finish(f))

        for key, (path, st) in found.items():
            s = by_key.get(key)
            if s is not None:
                start = int(s.get('pos') or 0)
                head = s.get('head')
            elif st.st_mtime >= since - 1:
                start, head = 0, None   # new, or written to, since last run
            else:
                start, head = st.st_size, None
            f = self._open(path, st, start, head)
            if f is not None:
                log('Following %s from byte %d' % (path, f.pos))
                self.files[key] = f
        return out

    def _find_inode(self, path, key):
        d = os.path.dirname(path) or '.'
        try:
            names = os.listdir(d)
        except OSError:
            return None
        for name in names:
            p = os.path.join(d, name)
            try:
                st = os.stat(p)
            except OSError:
                continue
            if (st.st_dev, st.st_ino) == key and stat.S_ISREG(st.st_mode):
                return p, st
        return None

    def _open(self, path, st, start, head_hex=None):
        try:
            fd = os.open(path, os.O_RDONLY)
        except OSError as exc:
            log_error('Cannot open %s: %s' % (path, exc))
            return None
        fst = os.fstat(fd)
        if (fst.st_dev, fst.st_ino) != (st.st_dev, st.st_ino):
            os.close(fd)   # replaced between stat and open: next poll
            return None
        f = _ZnFile(path, fd, fst.st_dev, fst.st_ino)
        if start > fst.st_size:
            start = 0      # truncated since the position was saved
        if head_hex is not None and start > 0:
            try:
                want = bytes.fromhex(head_hex)
            except ValueError:
                want = b''
            if os.pread(fd, len(want), 0) != want:
                start = 0  # different content at the same inode: rewritten
        f.pos = start
        os.lseek(fd, start, os.SEEK_SET)
        self._update_head(f)
        return f

    def _update_head(self, f):
        n = min(ZN_HEAD, f.pos + len(f.buf))
        if len(f.head) < n:
            f.head = os.pread(f.fd, n, 0)

    def _rewritten(self, f):
        try:
            size = os.fstat(f.fd).st_size
        except OSError:
            return False
        if size < f.pos + len(f.buf):
            return True
        return bool(f.head) and os.pread(f.fd, len(f.head), 0) != f.head

    def _read(self, f, final=False):
        out = []
        if self._rewritten(f):
            log_warn('%s was truncated or rewritten, reading it from the start' % f.path)
            f.pos, f.buf, f.head = 0, b'', b''
            os.lseek(f.fd, 0, os.SEEK_SET)
        got = 0
        while True:
            try:
                chunk = os.read(f.fd, 65536)
            except OSError as exc:
                log_error('Cannot read %s: %s' % (f.path, exc))
                break
            if not chunk:
                break
            f.buf += chunk
            got += len(chunk)
            if got >= ZN_READ_BUDGET and not final:
                self.more = True
                break
        if b'\n' in f.buf:
            parts = f.buf.split(b'\n')
            f.buf = parts.pop()
            for line in parts:
                f.pos += len(line) + 1
                out.append((f.path, line))
        while len(f.buf) > ZN_MAX_LINE:
            out.append((f.path, f.buf[:ZN_MAX_LINE]))
            f.buf = f.buf[ZN_MAX_LINE:]
            f.pos += ZN_MAX_LINE
        if final and f.buf:
            out.append((f.path, f.buf))
            f.pos += len(f.buf)
            f.buf = b''
        self._update_head(f)
        return out

    def _finish(self, f):
        """Read a file that is going away to its end, then close it."""
        out = self._read(f, final=True)
        try:
            os.close(f.fd)
        except OSError:
            pass
        return out


# Lines waiting to be delivered. Kept in memory; the tool saves items()
# together with the read positions in one state file, so after a crash or
# restart nothing read is lost (at worst a few lines are sent twice).

ZN_QUEUE_MAX_LINES = 20000
ZN_QUEUE_MAX_BYTES = 8 << 20

class ZnQueue:
    def __init__(self, saved=None):
        saved = saved or {}
        self.items = [str(x) for x in (saved.get('items') or [])]
        self.dropped = int(saved.get('dropped') or 0)
        self.size = sum(len(x) for x in self.items)
        # When the oldest waiting line arrived (for batching). Unknown after
        # a restart: treat as old, send soon.
        self.since = 0.0 if self.items else None

    def __len__(self):
        return len(self.items)

    def add(self, line):
        if self.since is None:
            self.since = time.monotonic()
        self.items.append(line)
        self.size += len(line)
        drop = 0
        while len(self.items) - drop > ZN_QUEUE_MAX_LINES or self.size > ZN_QUEUE_MAX_BYTES:
            self.size -= len(self.items[drop])
            drop += 1
            if drop >= len(self.items):
                break
        if drop:
            if not self.dropped:
                log_warn('Queue full (%d lines waiting), dropping the oldest lines'
                         % len(self.items))
            del self.items[:drop]
            self.dropped += drop

    def done(self, n, rest=None):
        """The first n items were delivered; rest replaces the next item
        (the undelivered part of a line split across messages)."""
        self.size -= sum(len(x) for x in self.items[:n])
        del self.items[:n]
        if rest is not None and self.items:
            self.size += len(rest) - len(self.items[0])
            self.items[0] = rest
        if not self.items:
            self.since = None

    def state(self):
        return {'items': self.items, 'dropped': self.dropped}


# HTTP with urllib (no third-party packages). Honors https_proxy etc.

def zn_post_form(url, fields, timeout=15):
    """POST form fields. Returns (status, parsed JSON or None, error text).
    status is None when no HTTP response came back at all."""
    data = urllib.parse.urlencode(fields).encode('utf-8')
    req = urllib.request.Request(url, data=data, method='POST')
    req.add_header('User-Agent', 'zn-tools')
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            status, body = resp.status, resp.read()
    except urllib.error.HTTPError as exc:
        status = exc.code
        try:
            body = exc.read()
        except (OSError, http.client.HTTPException):
            body = b''
    except urllib.error.URLError as exc:
        return None, None, str(exc.reason)
    except (OSError, socket.timeout, http.client.HTTPException, ValueError) as exc:
        return None, None, str(exc) or exc.__class__.__name__
    try:
        doc = json.loads(body.decode('utf-8', 'replace'))
    except ValueError:
        doc = None
    return status, doc, '' if doc is not None else body[:200].decode('utf-8', 'replace')

def zn_get(url, timeout=15, max_bytes=256 << 20, headers=None):
    """GET url. Returns (status, body bytes, error text); status is None
    when no HTTP response came back. A body over max_bytes is an error."""
    req = urllib.request.Request(url, method='GET')
    req.add_header('User-Agent', 'zn-tools')
    for k, v in (headers or {}).items():
        req.add_header(k, v)
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            status, body = resp.status, resp.read(max_bytes + 1)
    except urllib.error.HTTPError as exc:
        try:
            body = exc.read(4096)
        except (OSError, http.client.HTTPException):
            body = b''
        return exc.code, body, 'HTTP %s' % exc.code
    except urllib.error.URLError as exc:
        return None, b'', str(exc.reason)
    except (OSError, socket.timeout, http.client.HTTPException, ValueError) as exc:
        return None, b'', str(exc) or exc.__class__.__name__
    if len(body) > max_bytes:
        return status, b'', 'response larger than %d bytes' % max_bytes
    return status, body, ''


# log2tg: forward new lines of log files to a Telegram chat.
#
# Run by the shell part of log2tg (never by hand):
#   python3 - run     follow files and send (log2tg -x)
#   python3 - check   validate settings and exit (log2tg add)
# Settings come from the environment: LOG2TG_CONF (a config file written by
# `log2tg add`) or LOG2TG_FILE, _TOKEN, _CHAT, _BATCH, _TS, _EXCLUDE,
# _PREFIX. LOG2TG_STATE is where read positions and unsent lines are kept
# (none: memory only). LOG2TG_API_URL overrides https://api.telegram.org.

TG_MAX = 4096       # Telegram's limit, in UTF-16 code units
SEND_GAP = 1.0      # seconds between messages (Telegram: ~1 per second per chat)
SAVE_EVERY = 2.0    # seconds between state saves while running
POLL = 1.0          # seconds between file checks

KEYS = ('file', 'token', 'chat', 'batch', 'ts', 'exclude', 'prefix')

def read_conf(path):
    conf = {}
    try:
        with open(path, 'r', encoding='utf-8') as fh:
            for line in fh:
                line = line.rstrip('\r\n')
                if not line or line.startswith('#') or '=' not in line:
                    continue
                key, val = line.split('=', 1)
                if key in KEYS:
                    conf[key] = val
    except OSError as exc:
        raise ZnFatal('Cannot read %s: %s' % (path, exc))
    return conf

def load_settings():
    env = os.environ
    if env.get('LOG2TG_CONF'):
        conf = read_conf(env['LOG2TG_CONF'])
    else:
        conf = {k: env.get('LOG2TG_' + k.upper(), '') for k in KEYS}

    s = {
        'file': conf.get('file', ''),
        'token': conf.get('token', ''),
        'chat': conf.get('chat', ''),
        'ts': conf.get('ts', ''),
        'prefix': conf.get('prefix', ''),
        'exclude': None,
        'batch': 0,
        'api': (env.get('LOG2TG_API_URL') or 'https://api.telegram.org').rstrip('/'),
        'state': env.get('LOG2TG_STATE') or '',
    }
    ZN_SECRETS.append(s['token'])
    for key in ('file', 'token', 'chat'):
        if not s[key]:
            raise ZnFatal('Missing setting: %s' % key)
    try:
        s['batch'] = zn_interval(conf.get('batch') or '0')
    except ValueError:
        raise ZnFatal('Invalid batch interval: %s (e.g. 30s, 5m, 1h)' % conf.get('batch'))
    if conf.get('exclude'):
        try:
            s['exclude'] = re.compile(conf['exclude'])
        except re.error as exc:
            raise ZnFatal('Invalid exclude pattern %r: %s' % (conf['exclude'], exc))
    try:
        time.strftime(s['ts'])
    except ValueError as exc:
        raise ZnFatal('Invalid timestamp format %r: %s' % (s['ts'], exc))
    return s

def format_line(s, raw):
    """Log line -> message line, or None to skip it."""
    text = raw.decode('utf-8', 'replace').rstrip('\r')
    if s['exclude'] is not None and s['exclude'].search(text):
        return None
    header = s['prefix'] + (time.strftime(s['ts']) if s['ts'] else '')
    if header:
        return '%s: %s' % (header, text)
    if not text.strip():
        return None   # Telegram refuses blank messages
    return text

def u16len(text):
    return len(text.encode('utf-16-le')) // 2

def u16cut(text, limit):
    """Longest prefix of text that is at most limit UTF-16 units."""
    n = 0
    for i, ch in enumerate(text):
        n += 2 if ord(ch) > 0xFFFF else 1
        if n > limit:
            return text[:i]
    return text

def next_message(items, dropped):
    """Pack queued lines into one message. Returns (text, lines used, rest of
    a line split across messages or None)."""
    if dropped:
        return ('[log2tg] %d older lines were dropped: the queue was full' % dropped,
                0, None)
    lines = []
    size = 0
    for line in items:
        n = u16len(line) + (1 if lines else 0)
        if size + n <= TG_MAX:
            lines.append(line)
            size += n
            continue
        if lines:
            break
        # One line longer than a message: send as much as fits.
        piece = u16cut(line, TG_MAX)
        return piece, 0, line[len(piece):]
    return '\n'.join(lines), len(lines), None

class Sender:
    def __init__(self, s):
        self.s = s
        self.chat = s['chat']
        self.url = '%s/bot%s/sendMessage' % (s['api'], s['token'])
        self.fails = 0
        self.next_at = 0.0
        self.last_error = None

    def ready(self, now):
        return now >= self.next_at

    def _wait(self, seconds, error):
        self.next_at = time.monotonic() + seconds
        if error != self.last_error or self.fails in (1, 5) or self.fails % 20 == 0:
            log_error('%s, retrying in %ds' % (error, seconds))
        self.last_error = error

    def send(self, queue):
        """Try to send the next message. True if something was delivered."""
        note = queue.dropped > 0
        text, used, rest = next_message(queue.items, queue.dropped)
        status, doc, err = zn_post_form(self.url, {
            'chat_id': self.chat,
            'text': text,
            'disable_web_page_preview': 'true',
        })
        doc = doc if isinstance(doc, dict) else {}
        params = doc.get('parameters') if isinstance(doc.get('parameters'), dict) else {}
        desc = doc.get('description') or err or ''

        if status == 200 and doc.get('ok'):
            queue.dropped = 0
            if not note:
                queue.done(used, rest)
            if self.fails:
                log('Telegram reachable again, sending %d waiting lines' % (len(queue) + used))
            self.fails = 0
            self.last_error = None
            self.next_at = time.monotonic() + SEND_GAP
            return True

        self.fails += 1
        if params.get('migrate_to_chat_id'):
            self.chat = str(params['migrate_to_chat_id'])
            log_warn('The group became a supergroup, its chat id is now %s. '
                     'Update the setting: log2tg add NAME ... -c %s' % (self.chat, self.chat))
            self.next_at = 0.0
            return False
        if status == 429:
            try:
                wait = int(params.get('retry_after') or 5)
            except (TypeError, ValueError):
                wait = 5
            self._wait(max(1, wait), 'Telegram rate limit (429)')
            return False
        if status in (401, 403, 404) or (status == 400 and 'chat not found' in desc.lower()):
            # Settings problem (token, chat, bot not in the chat): keep the
            # lines and keep trying, the user can fix it without losing any.
            self._wait(min(300, 30 * self.fails),
                       'Telegram refused the message (%s %s): check the token and chat id'
                       % (status, desc))
            return False
        if status == 400:
            # This message can never be sent (Telegram says it is invalid):
            # skip it so it doesn't block everything after it.
            log_error('Telegram rejected a message (%s), skipping it' % desc)
            if note:
                queue.dropped = 0
            else:
                queue.done(used, rest)
            self.next_at = time.monotonic() + SEND_GAP
            return False
        reason = ('HTTP %s %s' % (status, desc)).strip() if status else desc
        self._wait(min(60, 2 ** min(self.fails, 6)), 'Cannot reach Telegram (%s)' % reason)
        return False

def run(s):
    stop = ZnStop()
    state = {}
    lock = None
    if s['state']:
        lock = zn_lock(s['state'] + '.lock')
        if lock is None:
            raise ZnFatal('Another log2tg is already running with %s '
                          '(is the service running? see: log2tg ls)' % s['state'])
        state = zn_read_json(s['state']) or {}

    tailer = ZnTailer(s['file'], state.get('tail') if state else None)
    queue = ZnQueue(state.get('queue'))
    sender = Sender(s)
    log('Forwarding %s to Telegram chat %s%s' % (
        s['file'], s['chat'], ', batched every %ds' % s['batch'] if s['batch'] else ''))
    if len(queue):
        log('%d lines from the last run are waiting to be sent' % len(queue))

    saved_sig = None
    last_save = None   # save right after the first poll: a crash soon after
                       # a first start must not lose the starting positions
    while True:
        for _path, raw in tailer.poll():
            line = format_line(s, raw)
            if line is not None:
                queue.add(line)

        now = time.monotonic()
        if (len(queue) or queue.dropped) and sender.ready(now) \
                and (s['batch'] == 0 or queue.since is None
                     or now - queue.since >= s['batch'] or stop.requested):
            sender.send(queue)

        if s['state'] and (last_save is None or now - last_save >= SAVE_EVERY
                           or stop.requested):
            sig = state_sig(tailer, queue)
            if sig != saved_sig:
                save(s, tailer, queue)
                saved_sig = sig
            last_save = now

        if stop.requested:
            break
        if not tailer.more and not (len(queue) and sender.ready(time.monotonic())
                                    and s['batch'] == 0):
            stop.sleep(POLL)

    if s['state']:
        save(s, tailer, queue)
    tailer.close()
    if len(queue):
        log('Stopped, %d lines not sent yet%s' % (
            len(queue), ' (kept for the next start)' if s['state'] else ''))
    else:
        log('Stopped')
    return 0

def state_sig(tailer, queue):
    """Changes whenever the saved state would."""
    return (tuple((f.dev, f.ino, f.pos, f.head) for f in tailer.files.values()),
            len(queue), queue.size, queue.dropped, queue.items[0] if queue.items else None)

def save(s, tailer, queue):
    try:
        zn_write_json(s['state'], {'tail': tailer.positions(), 'queue': queue.state()})
    except OSError as exc:
        log_error('Cannot save state to %s: %s' % (s['state'], exc))

def main(argv):
    mode = argv[0] if argv else ''
    try:
        if mode == 'check':
            load_settings()
            return 0
        if mode == 'run':
            return run(load_settings())
        log_error('usage: log2tg.py run|check')
        return 2
    except ZnFatal as exc:
        log_error(exc)
        return 1

if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
ZN_PY_EOF
}

# log2tg: forward new lines of log files to a Telegram chat, as a systemd
# service per watched file or pattern. The work is done by the embedded
# Python part (zn_py_exec); this is the command line around it.

MARKER='# log2tg: managed'
NL='
'

show_help() {
  cat <<EOF
Usage: $TOOL_NAME add NAME -f FILE -k TOKEN -c CHAT [settings] [-y]
       $TOOL_NAME ls
       $TOOL_NAME rm NAME
       $TOOL_NAME -x NAME
       $TOOL_NAME -x -f FILE -k TOKEN -c CHAT [settings]

Send every new line written to FILE to a Telegram chat. Each NAME runs as
systemd service log2tg@NAME: a system service when added as root, a user
service (systemctl --user) otherwise.

Commands:
  add NAME      Create (or replace) and start service log2tg@NAME
  ls            List services and their state
  rm NAME       Stop and remove service log2tg@NAME and its saved state
  -x NAME       Run service NAME in the foreground (stop the service first)
  -x            Run with the settings given, in the foreground (Ctrl-C to
                stop); nothing is saved, so a restart starts from new lines

Settings:
  -f FILE       Log file, or a quoted glob pattern ("/var/log/app/*.log")
  -k TOKEN      Bot token from @BotFather; '-k -' reads it from stdin,
                which keeps it out of ps and your shell history
  -c CHAT       Chat id (e.g. -1001234567890) or @channelname
  -b INTERVAL   Collect lines and send them together every INTERVAL: a
                number with optional s, m, h or d (default: send at once)
  -t FORMAT     Start each line with the time in this strftime format,
                e.g. '%Y-%m-%d %H:%M:%S'
  -e PATTERN    Skip lines matching this regular expression (Python re)
  -p PREFIX     Start each line with this text
  -y            Replace an existing NAME without asking

A forwarded line looks like: PREFIX TIME: line (the ': ' only appears if
-p or -t is set). Lines are kept on disk until Telegram accepts them, and
log rotation (rename or copytruncate) is followed. Needs python3 (3.7+).

NAME may contain letters, digits, '_' and '-'.

Options:
$(zn_help_common)

Examples:
  $TOOL_NAME -x -f /var/log/app.log -k - -c -1001234567890 <token.txt
  $TOOL_NAME add app -f /var/log/app.log -k - -c -1001234567890 -e DEBUG <token.txt
  $TOOL_NAME add web -f '/var/log/nginx/*error.log' -k - -c @mychannel <token.txt
  $TOOL_NAME ls
  $TOOL_NAME rm app
EOF
}

self_path() {
  readlink -f "$0" 2>/dev/null || printf '%s\n' "$0"
}

is_installed_copy() {
  _self=$(self_path)
  [ "$_self" = "${_self%/bin/*}/bin/$TOOL_NAME" ]
}

# Settings and state belong to whoever runs log2tg (root: /opt/log2tg,
# others: ~/.local/log2tg), wherever the program itself is installed.
conf_dir() { printf '%s/conf\n' "$(zn_default_prefix)"; }
state_dir() { printf '%s/state\n' "$(zn_default_prefix)"; }

unit_dir() {
  if is_root; then
    printf '/etc/systemd/system\n'
  else
    printf '%s/systemd/user\n' "${XDG_CONFIG_HOME:-$HOME/.config}"
  fi
}

sctl() {
  if is_root; then systemctl "$@"; else systemctl --user "$@"; fi
}

scope_hint() {
  if is_root; then printf 'journalctl -u log2tg@%s\n' "$1"; else printf 'journalctl --user -u log2tg@%s\n' "$1"; fi
}

validate_name() {
  case $1 in
    ''|*[!A-Za-z0-9_-]*) die "Invalid NAME (letters, digits, '_' and '-' only): '$1'" ;;
  esac
}

require_systemd() {
  command -v systemctl >/dev/null 2>&1 || die "systemctl not found: services need systemd (use -x to run in the foreground)"
  if is_root; then
    [ -d /run/systemd/system ] || die "systemd is not running here: services need systemd (use -x to run in the foreground)"
  else
    systemctl --user show-environment >/dev/null 2>&1 \
      || die "No systemd user session (log in directly or over ssh, not with su; or add it as root)"
  fi
}

# parse_settings ADD? ARGS...: sets FILE TOKEN CHAT BATCH TS EXCLUDE PREFIX_TEXT ASSUME_YES.
parse_settings() {
  allow_y=$1
  shift
  FILE='' TOKEN='' CHAT='' BATCH='' TS='' EXCLUDE='' PREFIX_TEXT='' ASSUME_YES=''
  while [ $# -gt 0 ]; do
    case $1 in
      -f|-k|-c|-b|-t|-e|-p)
        [ $# -ge 2 ] || die "$1 needs a value"
        case $1 in
          -f) FILE=$2 ;;
          -k) TOKEN=$2 ;;
          -c) CHAT=$2 ;;
          -b) BATCH=$2 ;;
          -t) TS=$2 ;;
          -e) EXCLUDE=$2 ;;
          -p) PREFIX_TEXT=$2 ;;
        esac
        shift 2
        ;;
      -y)
        [ "$allow_y" = add ] || die "-y only applies to add"
        ASSUME_YES=1
        shift
        ;;
      *) die "Unknown option: $1 (see $TOOL_NAME -h)" ;;
    esac
  done

  if [ "$TOKEN" = - ]; then
    IFS= read -r TOKEN || [ -n "$TOKEN" ] || die "-k -: no token on stdin"
    TOKEN=$(printf '%s' "$TOKEN" | tr -d ' \r\t')
  fi

  [ -n "$FILE" ] || die "-f FILE is required"
  [ -n "$TOKEN" ] || die "-k TOKEN is required"
  [ -n "$CHAT" ] || die "-c CHAT is required"
  for v in "$FILE" "$TS" "$EXCLUDE" "$PREFIX_TEXT"; do
    case $v in *"$NL"*) die "Settings can't contain line breaks" ;; esac
  done
  _tid=${TOKEN%%:*}
  case $TOKEN in
    *:*:*|*:|*[!A-Za-z0-9_:-]*) die "Invalid bot token (expected digits:letters, as given by @BotFather)" ;;
    *:*) ;;
    *) die "Invalid bot token (expected digits:letters, as given by @BotFather)" ;;
  esac
  case $_tid in
    ''|*[!0-9]*) die "Invalid bot token (expected digits:letters, as given by @BotFather)" ;;
  esac
  case $CHAT in
    -[0-9]*|[0-9]*)
      case ${CHAT#-} in *[!0-9]*) die "Invalid chat id: $CHAT (a number, or @channelname)" ;; esac ;;
    @?????*)
      case ${CHAT#@} in *[!A-Za-z0-9_]*) die "Invalid chat: $CHAT (a number, or @channelname)" ;; esac ;;
    *) die "Invalid chat: $CHAT (a number, or @channelname)" ;;
  esac
  if [ -n "$BATCH" ]; then
    _num=${BATCH%[smhd]}
    case $_num in ''|*[!0-9]*) die "Invalid interval: $BATCH (e.g. 30s, 5m, 1h)" ;; esac
  fi

  # Regex and time format are checked by Python itself.
  zn_require_python
  (settings_env && zn_py_exec check) || exit 1
}

settings_env() {
  LOG2TG_FILE=$FILE LOG2TG_TOKEN=$TOKEN LOG2TG_CHAT=$CHAT LOG2TG_BATCH=$BATCH \
    LOG2TG_TS=$TS LOG2TG_EXCLUDE=$EXCLUDE LOG2TG_PREFIX=$PREFIX_TEXT
  export LOG2TG_FILE LOG2TG_TOKEN LOG2TG_CHAT LOG2TG_BATCH LOG2TG_TS LOG2TG_EXCLUDE LOG2TG_PREFIX
  unset LOG2TG_CONF LOG2TG_STATE
}

# conf_get FILE KEY
conf_get() {
  sed -n "s/^$2=//p" "$1" | head -n 1
}

is_ours() {
  [ -f "$1" ] && grep -qx "$MARKER" "$1" 2>/dev/null
}

confirm_replace() {
  [ -z "$ASSUME_YES" ] || return 0
  [ -t 0 ] || die "log2tg@$1 already exists; use -y to replace it"
  printf 'log2tg@%s already exists. Replace it? [y/N] ' "$1" >&2
  read -r _ans || _ans=
  case $_ans in y|Y|yes|YES) ;; *) die "Aborted" ;; esac
}

cmd_add() {
  NAME=$1
  validate_name "$NAME"
  shift
  parse_settings add "$@"
  require_systemd
  is_installed_copy || die "Services must run an installed $TOOL_NAME, not $(self_path) (install it first, see $TOOL_NAME -h)"
  _self=$(self_path)
  case $_self in
    *[!A-Za-z0-9/_.,:@+=~-]*) die "Can't run from $_self in a systemd unit (spaces or special characters in the path)" ;;
  esac

  _conf_dir=$(conf_dir)
  _state_dir=$(state_dir)
  _conf=$_conf_dir/$NAME
  _unit_dir=$(unit_dir)
  _unit=$_unit_dir/log2tg@$NAME.service
  [ -e "$_conf" ] && confirm_replace "$NAME"

  # conf holds the bot token: only the owner may read it.
  mkdir -p "$_conf_dir" "$_state_dir/$NAME" "$_unit_dir" || die "Could not create $_conf_dir or $_state_dir"
  chmod 700 "$_conf_dir" "$_state_dir" "$_state_dir/$NAME" || die "Could not set permissions on $_conf_dir"
  (
    umask 077
    {
      printf '%s\n' "$MARKER"
      printf '# Do not edit by hand, use: %s add %s ...\n' "$TOOL_NAME" "$NAME"
      printf 'file=%s\ntoken=%s\nchat=%s\nbatch=%s\nts=%s\nexclude=%s\nprefix=%s\n' \
        "$FILE" "$TOKEN" "$CHAT" "$BATCH" "$TS" "$EXCLUDE" "$PREFIX_TEXT"
    } >"$_conf.new" && chmod 600 "$_conf.new" && mv -f "$_conf.new" "$_conf"
  ) || die "Could not write $_conf"

  if is_root; then
    _after="After=network-online.target${NL}Wants=network-online.target"
    _wanted=multi-user.target
  else
    _after=
    _wanted=default.target
  fi
  # %% is a literal % in unit files.
  _desc=$(printf '%s' "$FILE" | sed 's/%/%%/g')
  cat >"$_unit.new" <<EOF || die "Could not write $_unit"
# Managed by log2tg. Do not edit by hand; use: $TOOL_NAME add $NAME ...
[Unit]
Description=log2tg ($NAME): $_desc
$_after
StartLimitIntervalSec=0

[Service]
Type=simple
ExecStart=$_self -x $NAME
Restart=on-failure
RestartSec=10

[Install]
WantedBy=$_wanted
EOF
  { chmod 644 "$_unit.new" && mv -f "$_unit.new" "$_unit"; } || die "Could not write $_unit"

  sctl daemon-reload || die "systemctl daemon-reload failed"
  sctl enable -q "log2tg@$NAME.service" || die "Could not enable log2tg@$NAME"
  sctl restart "log2tg@$NAME.service" || die "Could not start log2tg@$NAME (see: $(scope_hint "$NAME"))"
  sleep 1
  sctl is-active -q "log2tg@$NAME.service" || die "log2tg@$NAME stopped right after starting, see: $(scope_hint "$NAME")"
  log "Started log2tg@$NAME: $FILE -> $CHAT"
  log "Log: $(scope_hint "$NAME")"

  if ! is_root; then
    _linger=$(loginctl show-user "$(id -un)" -p Linger --value 2>/dev/null || true)
    if [ "$_linger" != yes ]; then
      log_warn "User services stop when you log out and don't start at boot. To keep log2tg@$NAME running:"
      log_warn "  sudo loginctl enable-linger $(id -un)"
    fi
  fi
}

# Prints "NAME<TAB>CONF" for every configured service.
list_instances() {
  for _f in "$(conf_dir)"/*; do
    is_ours "$_f" || continue
    printf '%s\t%s\n' "${_f##*/}" "$_f"
  done
}

cmd_ls() {
  [ $# -eq 0 ] || die "ls takes no arguments"
  list_instances | while IFS="$(printf '\t')" read -r _name _file; do
    _state=-
    if command -v systemctl >/dev/null 2>&1; then
      _state=$(sctl is-active "log2tg@$_name.service" 2>/dev/null) || true
      [ -n "$_state" ] || _state=unknown
    fi
    _b=$(conf_get "$_file" batch)
    printf '%s\t%s\t%s\t%s\t%s\n' "$_name" "$(conf_get "$_file" file)" "$(conf_get "$_file" chat)" \
      "${_b:--}" "$_state"
  done | awk -F '\t' '
    { for (i = 1; i <= 5; i++) { c[NR, i] = $i; if (length($i) > w[i]) w[i] = length($i) } }
    END {
      if (NR == 0) { print "No log2tg services"; exit }
      split("NAME FILE CHAT BATCH STATE", h, " ")
      for (i = 1; i <= 5; i++) if (length(h[i]) > w[i]) w[i] = length(h[i])
      fmt = "%-" w[1] "s  %-" w[2] "s  %-" w[3] "s  %-" w[4] "s  %s\n"
      printf fmt, h[1], h[2], h[3], h[4], h[5]
      for (r = 1; r <= NR; r++) printf fmt, c[r, 1], c[r, 2], c[r, 3], c[r, 4], c[r, 5]
    }'
}

cmd_rm() {
  [ $# -eq 1 ] || die "Usage: $TOOL_NAME rm NAME"
  validate_name "$1"
  _conf=$(conf_dir)/$1
  is_ours "$_conf" || die "No log2tg service named '$1' (see: $TOOL_NAME ls)"

  if command -v systemctl >/dev/null 2>&1; then
    sctl disable -q --now "log2tg@$1.service" 2>/dev/null || true
  fi
  rm -f "$(unit_dir)/log2tg@$1.service" "$_conf" || die "Could not remove log2tg@$1"
  rm -rf "$(state_dir)/${1:?}"
  if command -v systemctl >/dev/null 2>&1; then
    sctl daemon-reload 2>/dev/null || true
    sctl reset-failed "log2tg@$1.service" 2>/dev/null || true
  fi
  log "Stopped and removed log2tg@$1"
}

cmd_exec() {
  if [ $# -ge 1 ] && [ "${1#-}" = "$1" ]; then
    [ $# -eq 1 ] || die "-x NAME takes no settings (they come from: $TOOL_NAME add $1 ...)"
    validate_name "$1"
    _conf=$(conf_dir)/$1
    is_ours "$_conf" || die "No log2tg service named '$1' (see: $TOOL_NAME ls)"
    zn_require_python
    _state=$(state_dir)/$1
    { mkdir -p "$_state" && chmod 700 "$(state_dir)" "$_state"; } || die "Could not create $_state"
    LOG2TG_CONF=$_conf LOG2TG_STATE=$_state/state.json
    export LOG2TG_CONF LOG2TG_STATE
    zn_py_exec run
  fi
  parse_settings x "$@"
  settings_env
  zn_py_exec run
}

# After -U: running services still execute the old code until restarted.
tool_post_update() {
  _names=$(list_instances | cut -f1)
  [ -n "$_names" ] || return 0
  if ! command -v systemctl >/dev/null 2>&1 || ! sctl show-environment >/dev/null 2>&1; then
    if is_root; then _cmd=systemctl; else _cmd='systemctl --user'; fi
    log_warn "Running log2tg services use the old version until restarted: $_cmd restart 'log2tg@*'"
    return 0
  fi
  for _n in $_names; do
    if sctl is-active -q "log2tg@$_n.service" 2>/dev/null; then
      sctl restart "log2tg@$_n.service" || return 1
      log "Restarted log2tg@$_n"
    fi
  done
}

main() {
  zn_common_opt "$@"
  case $1 in
    add)
      shift
      [ $# -ge 1 ] || die "Usage: $TOOL_NAME add NAME -f FILE -k TOKEN -c CHAT [settings]"
      cmd_add "$@"
      ;;
    ls) shift; cmd_ls "$@" ;;
    rm) shift; cmd_rm "$@" ;;
    -x) shift; cmd_exec "$@" ;;
    "") show_help >&2; exit 1 ;;
    *) die "Unknown command: $1 (see $TOOL_NAME -h)" ;;
  esac
}

main "$@"
