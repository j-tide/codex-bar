#!/usr/bin/env bash
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
composer="$(dirname "$(xcode-select -p)")/Applications/Icon Composer.app"
renderer="$composer/Contents/Executables/ictool"
output="$repo/codexBar/Assets.xcassets/AppIcon.appiconset"
scratch="$(mktemp -d -t gauge-icon)"
trap 'rm -rf "$scratch"' EXIT

"$renderer" "$repo/codexBar/AppIcon.icon" --export-image \
  --output-file "$scratch/Gauge.png" --platform macOS --rendition Default \
  --width 1024 --height 1024 --scale 1

for size in 16 32 64 128 256 512 1024; do
  sips -z "$size" "$size" "$scratch/Gauge.png" --out "$output/icon_${size}.png" >/dev/null
done
