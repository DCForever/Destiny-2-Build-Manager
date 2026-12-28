#!/usr/bin/env bash
set -euo pipefail

# Launches the real Flutter desktop app (lib/main_verify.dart) under Xvfb
# using an isolated data dir created under ${TMPDIR:-/tmp}/verify-destiny.*
# with an ownership marker (.verify-destiny-owned), and waits until Flutter
# Driver confirms the UI is usable (health=ok + new_ui_nav_rail visible).
#
# Usage:
#   launch.sh --state-dir <dir> --evidence-dir <dir> [--data-dir <nonexistent-path-under-tmp-prefix>] [--mode apply-dry-run|fill-in|builds-library|dim-csv-import] [--timeout 120]

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SKILL_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
REPO_ROOT="$(cd "$SKILL_DIR/../../.." && pwd)"
HOST_DIR="$REPO_ROOT/flutter/apps/windows_host"
FIXTURES_DIR="$SKILL_DIR/fixtures"

STATE_DIR=""
DATA_DIR=""
EVIDENCE_DIR=""
MODE="apply-dry-run"
TIMEOUT_SEC=120

while [[ $# -gt 0 ]]; do
  case "$1" in
    --state-dir) STATE_DIR="$2"; shift 2 ;;
    --data-dir) DATA_DIR="$2"; shift 2 ;;
    --evidence-dir) EVIDENCE_DIR="$2"; shift 2 ;;
    --mode) MODE="$2"; shift 2 ;;
    --timeout) TIMEOUT_SEC="$2"; shift 2 ;;
    *)
      echo "Unknown arg: $1" >&2
      exit 2
      ;;
  esac
done

if [[ -z "$STATE_DIR" || -z "$EVIDENCE_DIR" ]]; then
  echo "Usage: $0 --state-dir <dir> --evidence-dir <dir> [--data-dir <nonexistent-path>] [--mode apply-dry-run|fill-in|builds-library|dim-csv-import] [--timeout 120]" >&2
  exit 2
fi

SAFE_TMP_ROOT="$(realpath -e "${TMPDIR:-/tmp}")"
if [[ -z "$SAFE_TMP_ROOT" || "$SAFE_TMP_ROOT" == "/" || ! -d "$SAFE_TMP_ROOT" ]]; then
  echo "REFUSE: invalid TMPDIR root '$SAFE_TMP_ROOT'" >&2
  exit 2
fi

if [[ -r /proc/sys/kernel/random/uuid ]]; then
  SESSION_ID="$(tr -d '[:space:]' < /proc/sys/kernel/random/uuid)"
else
  SESSION_ID="verify-$(date -u +%Y%m%dT%H%M%SZ)-$$-$RANDOM"
fi

# Create data dir with mktemp under fixed prefix, or refuse any existing caller path.
if [[ -z "$DATA_DIR" ]]; then
  DATA_DIR="$(mktemp -d "${SAFE_TMP_ROOT}/verify-destiny.XXXXXX")"
else
  if [[ -e "$DATA_DIR" || -L "$DATA_DIR" ]]; then
    echo "REFUSE: --data-dir already exists (will not reuse or overwrite): $DATA_DIR" >&2
    exit 2
  fi
  DATA_PARENT="$(dirname "$DATA_DIR")"
  DATA_BASE="$(basename "$DATA_DIR")"
  if [[ ! -d "$DATA_PARENT" ]]; then
    echo "REFUSE: parent directory does not exist for --data-dir: $DATA_DIR" >&2
    exit 2
  fi
  REAL_PARENT="$(realpath -e "$DATA_PARENT")"
  if [[ "$REAL_PARENT" != "$SAFE_TMP_ROOT" ]]; then
    echo "REFUSE: --data-dir must sit directly under $SAFE_TMP_ROOT (got parent $REAL_PARENT)" >&2
    exit 2
  fi
  if [[ ! "$DATA_BASE" =~ ^verify-destiny\.[A-Za-z0-9._-]+$ ]]; then
    echo "REFUSE: --data-dir basename must start with 'verify-destiny.' (got $DATA_BASE)" >&2
    exit 2
  fi
  mkdir "$DATA_DIR"
  DATA_DIR="$(realpath -e "$DATA_DIR")"
fi

mkdir -p "$STATE_DIR" "$EVIDENCE_DIR"

# Seed the freshly created empty data directory, then stamp ownership marker.
"$SCRIPT_DIR/seed-data.sh" "$DATA_DIR" "$MODE"
printf '%s\n' "$SESSION_ID" > "$DATA_DIR/.verify-destiny-owned"

AUDIT_LOG="$EVIDENCE_DIR/verify_audit.jsonl"
: > "$AUDIT_LOG"

cat > "$STATE_DIR/session.env" <<EOF
REPO_ROOT=$REPO_ROOT
HOST_DIR=$HOST_DIR
ENTRYPOINT=lib/main_verify.dart
SESSION_ID=$SESSION_ID
MODE=$MODE
DATA_DIR=$DATA_DIR
EVIDENCE_DIR=$EVIDENCE_DIR
AUDIT_LOG=$AUDIT_LOG
EOF

FIXTURE_SESSION="0"
if [[ "$MODE" == "apply-dry-run" ]]; then
  FIXTURE_SESSION="1"
fi

# Pick an unused X display number and start Xvfb.
DISPLAY_FILE="$STATE_DIR/xvfb_display.txt"
rm -f "$DISPLAY_FILE"
Xvfb -screen 0 1440x900x24 -nolisten tcp -displayfd 3 3>"$DISPLAY_FILE" \
  >"$STATE_DIR/xvfb.log" 2>&1 &
XVFB_PID=$!
echo "$XVFB_PID" > "$STATE_DIR/xvfb.pid"

for _ in $(seq 1 50); do
  if [[ -s "$DISPLAY_FILE" ]]; then
    break
  fi
  if ! kill -0 "$XVFB_PID" 2>/dev/null; then
    echo "ERROR: Xvfb exited early. Log:" >&2
    cat "$STATE_DIR/xvfb.log" >&2 || true
    exit 1
  fi
  sleep 0.1
done

if [[ ! -s "$DISPLAY_FILE" ]]; then
  echo "ERROR: Xvfb did not report a display number." >&2
  "$SCRIPT_DIR/cleanup.sh" --state-dir "$STATE_DIR" || true
  exit 1
fi

DISPLAY_NUM="$(tr -d '[:space:]' < "$DISPLAY_FILE")"
export DISPLAY=":$DISPLAY_NUM"

# Keep flutter run stdin open via a tracked FIFO + sleeper PID.
STDIN_FIFO="$STATE_DIR/flutter.stdin"
rm -f "$STDIN_FIFO"
mkfifo "$STDIN_FIFO"
sleep 86400 > "$STDIN_FIFO" &
STDIN_PID=$!
echo "$STDIN_PID" > "$STATE_DIR/stdin_keeper.pid"

FLUTTER_LOG="$STATE_DIR/flutter.log"
FLUTTER_PID_FILE="$STATE_DIR/flutter.pid"
GIT_HEAD="$(git -C "$REPO_ROOT" rev-parse --short HEAD 2>/dev/null || echo unknown)"

(
  cd "$HOST_DIR"
  env \
    DISPLAY="$DISPLAY" \
    XDG_DATA_HOME="$DATA_DIR" \
    VERIFY_DATA_DIR="$DATA_DIR" \
    VERIFY_SESSION_ID="$SESSION_ID" \
    VERIFY_AUDIT_LOG="$AUDIT_LOG" \
    VERIFY_PROFILE_FIXTURE="$FIXTURES_DIR/verify_profile_fixture.json" \
    VERIFY_FIXTURE_SESSION="$FIXTURE_SESSION" \
    WARLOCK_MATRIX_PATH="$DATA_DIR/seed_sources/warlock_matrix.json" \
    flutter run -d linux -t lib/main_verify.dart --pid-file="$FLUTTER_PID_FILE" \
    < "$STDIN_FIFO" > "$FLUTTER_LOG" 2>&1
) &
WRAPPER_PID=$!
echo "$WRAPPER_PID" > "$STATE_DIR/flutter_wrapper.pid"

# Wait for Dart VM Service URL in flutter.log.
VM_URL=""
DEADLINE=$((SECONDS + TIMEOUT_SEC))
while (( SECONDS < DEADLINE )); do
  if [[ -f "$FLUTTER_LOG" ]]; then
    VM_URL="$(grep -Eo 'http://127\.0\.0\.1:[0-9]+/[^[:space:]]+' "$FLUTTER_LOG" | head -n 1 || true)"
    if [[ -n "$VM_URL" ]]; then
      break
    fi
  fi
  if ! kill -0 "$WRAPPER_PID" 2>/dev/null; then
    echo "ERROR: flutter run exited before emitting VM Service URL. Log:" >&2
    cat "$FLUTTER_LOG" >&2 || true
    "$SCRIPT_DIR/cleanup.sh" --state-dir "$STATE_DIR" || true
    exit 1
  fi
  sleep 0.5
done

if [[ -z "$VM_URL" ]]; then
  echo "ERROR: timed out waiting for Dart VM Service URL after ${TIMEOUT_SEC}s." >&2
  tail -n 40 "$FLUTTER_LOG" >&2 || true
  "$SCRIPT_DIR/cleanup.sh" --state-dir "$STATE_DIR" || true
  exit 1
fi

echo "$VM_URL" > "$STATE_DIR/vm_service_url.txt"
VM_PORT="$(echo "$VM_URL" | sed -E 's#http://127\.0\.0\.1:([0-9]+)/.*#\1#')"

# Discover exact child app binary PID under flutter wrapper (never by global name).
APP_PID=""
find_descendant_app_pid() {
  local parent="$1"
  local child
  for child in $(pgrep -P "$parent" 2>/dev/null || true); do
    local cmd
    cmd="$(tr '\0' ' ' < "/proc/$child/cmdline" 2>/dev/null || true)"
    if [[ "$cmd" == *"destiny2_windows_host"* ]]; then
      echo "$child"
      return 0
    fi
    local nested
    nested="$(find_descendant_app_pid "$child" || true)"
    if [[ -n "$nested" ]]; then
      echo "$nested"
      return 0
    fi
  done
}

for _ in $(seq 1 20); do
  APP_PID="$(find_descendant_app_pid "$WRAPPER_PID" || true)"
  if [[ -n "$APP_PID" ]]; then
    break
  fi
  sleep 0.25
done

if [[ -n "$APP_PID" ]]; then
  echo "$APP_PID" > "$STATE_DIR/app.pid"
fi

cat > "$STATE_DIR/session.env" <<EOF
REPO_ROOT=$REPO_ROOT
HOST_DIR=$HOST_DIR
ENTRYPOINT=lib/main_verify.dart
SESSION_ID=$SESSION_ID
MODE=$MODE
GIT_HEAD=$GIT_HEAD
DISPLAY=$DISPLAY
DATA_DIR=$DATA_DIR
EVIDENCE_DIR=$EVIDENCE_DIR
AUDIT_LOG=$AUDIT_LOG
VM_URL=$VM_URL
VM_PORT=$VM_PORT
XVFB_PID=$XVFB_PID
STDIN_PID=$STDIN_PID
WRAPPER_PID=$WRAPPER_PID
APP_PID=$APP_PID
EOF

# Ready signal: usable UI via Flutter Driver (health=ok + new_ui_nav_rail visible).
PACKAGE_CONFIG="$REPO_ROOT/flutter/.dart_tool/package_config.json"
READY_OK=0
while (( SECONDS < DEADLINE )); do
  if (cd "$HOST_DIR" && dart run --packages="$PACKAGE_CONFIG" "$SCRIPT_DIR/check_driver_ready.dart" "$VM_URL" 15 >"$STATE_DIR/driver_ready.log" 2>&1); then
    READY_OK=1
    break
  fi
  if ! kill -0 "$WRAPPER_PID" 2>/dev/null; then
    echo "ERROR: flutter run died while waiting for driver readiness." >&2
    tail -n 40 "$FLUTTER_LOG" >&2 || true
    "$SCRIPT_DIR/cleanup.sh" --state-dir "$STATE_DIR" || true
    exit 1
  fi
  sleep 1
done

if [[ "$READY_OK" -ne 1 ]]; then
  echo "ERROR: app started but Flutter Driver readiness check failed." >&2
  cat "$STATE_DIR/driver_ready.log" >&2 || true
  tail -n 40 "$FLUTTER_LOG" >&2 || true
  "$SCRIPT_DIR/cleanup.sh" --state-dir "$STATE_DIR" || true
  exit 1
fi

echo "LAUNCH_OK vm_url=$VM_URL display=$DISPLAY data_dir=$DATA_DIR session_id=$SESSION_ID app_pid=${APP_PID:-unknown} wrapper_pid=$WRAPPER_PID xvfb_pid=$XVFB_PID"
