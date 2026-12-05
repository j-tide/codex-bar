#!/usr/bin/env bash
set -euo pipefail

helper="$TARGET_BUILD_DIR/$WRAPPER_NAME/Contents/Helpers/CodexAppBarNotifier.app"
mkdir -p "$helper/Contents/MacOS" "$helper/Contents/Resources"
cp "$SRCROOT/NotificationHelper/Info.plist" "$helper/Contents/Info.plist"
plutil -replace CFBundleVersion -string "$CURRENT_PROJECT_VERSION" "$helper/Contents/Info.plist"
plutil -replace CFBundleShortVersionString -string "$MARKETING_VERSION" "$helper/Contents/Info.plist"
cp "$TARGET_BUILD_DIR/$WRAPPER_NAME/Contents/Resources/AppIcon.icns" "$helper/Contents/Resources/AppIcon.icns"

arch="${CURRENT_ARCH:-$(uname -m)}"
if [[ "$arch" == "undefined_arch" ]]; then
  arch="$(uname -m)"
fi
xcrun swiftc \
  -parse-as-library \
  -sdk "$SDKROOT" \
  -target "${arch}-apple-macos${MACOSX_DEPLOYMENT_TARGET}" \
  -O \
  -framework AppKit \
  -framework UserNotifications \
  "$SRCROOT/codexBar/Support/NotificationIPC.swift" \
  "$SRCROOT/NotificationHelper/NotificationHelperApp.swift" \
  -o "$helper/Contents/MacOS/CodexAppBarNotifier"

# Xcode signs the enclosing app after this build phase.
if [[ "${CODE_SIGNING_ALLOWED:-YES}" == YES ]]; then
  helper_identity="${EXPANDED_CODE_SIGN_IDENTITY:-${CODE_SIGN_IDENTITY:--}}"
  helper_sign_args=(--force --sign "$helper_identity")
  if [[ "$helper_identity" != "-" && "${ENABLE_HARDENED_RUNTIME:-NO}" == YES ]]; then
    helper_sign_args+=(--options runtime)
  fi
  if [[ "${EXPANDED_CODE_SIGN_IDENTITY_NAME:-}" == "Developer ID Application:"* ]]; then
    helper_sign_args+=(--timestamp)
  fi
  /usr/bin/codesign "${helper_sign_args[@]}" "$helper"
fi
