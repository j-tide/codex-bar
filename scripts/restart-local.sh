#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
PROJECT="codexBar.xcodeproj"
SCHEME="codexBar"
CONFIGURATION="Debug"
DERIVED_DATA="$ROOT_DIR/DerivedData"
RUN_ROOT="$ROOT_DIR/build/local-run"
APP_NAME="codexAppBar.app"
PROCESS_NAME="codexAppBar"
HELPER_PROCESS_NAME="CodexAppBarNotifier"
BUILD_ONLY=0
RUN_ONLY=0
CLEAN=0
SKIP_KILL=0

usage() {
  cat <<'EOF'
Usage: scripts/restart-local.sh [options]

Options:
  --project PATH       xcodeproj path (default: codexBar.xcodeproj)
  --scheme NAME        scheme name (default: codexBar)
  --config CONFIG      build configuration (default: Debug)
  --derived-data PATH  build directory (default: <repository>/DerivedData)
  --build-only         only run xcodebuild, do not open app
  --run-only           validate and launch a copy of the existing built app
  --clean              pass `clean build` before compile
  --skip-kill          do not kill existing app process
  -h, --help           show this help

Note:
  Local builds use the single available Apple Development signing identity.
  Set CODEXBAR_SIGNING_IDENTITY to select a certificate, or '-' for ad hoc signing.
  Relative build directories are resolved from the repository root.
  Build output is expected at:
  <derived-data>/Build/Products/<CONFIG>/<app-name>
  Each launch uses a validated, independent copy under:
  <repository>/build/local-run/run.XXXXXX/<app-name>
  Keep these copies while their app or notification helper is running.
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --project)
      PROJECT="$2"
      shift 2
      ;;
    --scheme)
      SCHEME="$2"
      shift 2
      ;;
    --config)
      CONFIGURATION="$2"
      shift 2
      ;;
    --derived-data)
      DERIVED_DATA="$2"
      shift 2
      ;;
    --build-only)
      BUILD_ONLY=1
      shift
      ;;
    --run-only)
      RUN_ONLY=1
      shift
      ;;
    --clean)
      CLEAN=1
      shift
      ;;
    --skip-kill)
      SKIP_KILL=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      usage
      exit 2
      ;;
  esac
done

if [[ "$BUILD_ONLY" == "1" && "$RUN_ONLY" == "1" ]]; then
  echo "--build-only and --run-only cannot be used together." >&2
  exit 2
fi

if [[ "$DERIVED_DATA" != /* ]]; then
  DERIVED_DATA="$ROOT_DIR/$DERIVED_DATA"
fi
APP_PATH="$DERIVED_DATA/Build/Products/$CONFIGURATION/$APP_NAME"

run_build() {
  local identity="${CODEXBAR_SIGNING_IDENTITY:-}"
  if [[ -z "$identity" ]]; then
    local identities
    identities=$(security find-identity -v -p codesigning 2>/dev/null) || identities=
    identity=$(awk '/"Apple Development:/ { count++; hash=$2 } END { if (count == 1) print hash }' <<< "$identities")
    if [[ -z "$identity" ]]; then
      identity=-
      echo "Using ad hoc signing. Set CODEXBAR_SIGNING_IDENTITY to a development certificate to retain Accessibility access across rebuilds." >&2
    fi
  fi
  local build_target=(xcodebuild -project "$PROJECT" -scheme "$SCHEME" -configuration "$CONFIGURATION" -derivedDataPath "$DERIVED_DATA" CODE_SIGNING_ALLOWED=YES "CODE_SIGN_IDENTITY=$identity" CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM=)

  if [[ "$CLEAN" == "1" ]]; then
    build_target+=(clean)
  fi

  build_target+=(build)

  echo ">> xcodebuild: ${build_target[*]}"
  (cd "$ROOT_DIR" && "${build_target[@]}")
}

validate_app() {
  local app_path="$1"
  local hook_path="$app_path/Contents/Resources/codexbar-session-status-hook.py"
  if [[ ! -r "$app_path/Contents/Info.plist" ||
        ! -x "$app_path/Contents/MacOS/$PROCESS_NAME" ||
        ! -r "$hook_path" || ! -s "$hook_path" ]]; then
    echo "App bundle is incomplete: $app_path" >&2
    echo "Rebuild without --run-only before restarting; the current app was left running." >&2
    return 1
  fi
  if ! /usr/bin/plutil -lint "$app_path/Contents/Info.plist" >/dev/null ||
     ! /usr/bin/codesign --verify --deep --strict "$app_path"; then
    echo "App bundle validation failed: $app_path" >&2
    echo "Rebuild without --run-only before restarting; the current app was left running." >&2
    return 1
  fi
}

run_app() {
  validate_app "$APP_PATH"
  mkdir -p "$RUN_ROOT"
  local run_directory
  run_directory="$(mktemp -d "$RUN_ROOT/run.XXXXXX")"
  local run_app_path="$run_directory/$APP_NAME"
  # Never run from build output: temporary cleanup and clean builds can remove
  # resources while the executable stays alive. Unique copies also protect
  # earlier instances when --skip-kill is used.
  if ! /usr/bin/ditto "$APP_PATH" "$run_app_path" || ! validate_app "$run_app_path"; then
    rm -rf "$run_directory"
    echo "Could not prepare a complete runtime copy; the current app was left running." >&2
    return 1
  fi

  if [[ "$SKIP_KILL" == "0" ]]; then
    pkill -x "$PROCESS_NAME" || true
    sleep 0.5
    pkill -x "$HELPER_PROCESS_NAME" || true
  fi

  echo ">> Open: $run_app_path"
  open -n "$run_app_path"
  sleep 1
  pgrep -x "$PROCESS_NAME" || true
}

if [[ "$RUN_ONLY" == "1" ]]; then
  run_app
  exit 0
fi

run_build

if [[ "$BUILD_ONLY" == "0" ]]; then
  run_app
fi
