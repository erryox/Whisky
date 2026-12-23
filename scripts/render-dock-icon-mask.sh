#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/../WhiskyKit/Sources/WhiskyKit/Wine/DockIcon"
tool="$(xcode-select -p)/../Applications/Icon Composer.app/Contents/Executables/ictool"
temp="$(mktemp -d)"
trap 'rm -f "$temp/White.png"; rmdir "$temp"' EXIT

# Wine expects an 824px icon with 100px of transparent space on each side.
"$tool" "$PWD/Source/White.icon" --export-image --output-file "$temp/White.png" \
    --platform macOS --rendition Default --width 824 --height 824 --scale 1
sips --padToHeightWidth 1024 1024 "$temp/White.png" --out Resources/app-icon-roundrect-mask.png
