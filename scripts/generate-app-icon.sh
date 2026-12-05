#!/usr/bin/env bash
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
composer="$(dirname "$(xcode-select -p)")/Applications/Icon Composer.app"
renderer="$composer/Contents/Executables/ictool"
assets="$repo/codexBar/Assets.xcassets"
output="$assets/AppIcon.appiconset"
panel_logo="$assets/PanelLogo.imageset"
scratch="$(mktemp -d -t gauge-icon)"
trap 'rm -rf "$scratch"' EXIT

"$renderer" "$repo/codexBar/AppIcon.icon" --export-image \
  --output-file "$scratch/Gauge.png" --platform macOS --rendition Default \
  --width 1024 --height 1024 --scale 1

for size in 16 32 64 128 256 512 1024; do
  sips -z "$size" "$size" "$scratch/Gauge.png" --out "$output/icon_${size}.png" >/dev/null
done

"$renderer" "$repo/codexBar/AppIcon.icon" --export-image \
  --output-file "$scratch/GaugeDark.png" --platform macOS --rendition Dark \
  --width 1024 --height 1024 --scale 1

cp "$output/icon_64.png" "$panel_logo/light.png"
sips -z 64 64 "$scratch/GaugeDark.png" --out "$panel_logo/dark.png" >/dev/null
