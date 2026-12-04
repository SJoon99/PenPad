#!/usr/bin/env bash
set -euo pipefail

if [[ "$(uname -s)" != Darwin ]]; then
    echo "PenPad's macOS receiver requires macOS and Xcode 16 or later to build." >&2
    exit 1
fi

macos_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
repo_dir="$(cd -- "$macos_dir/.." && pwd)"
source_dir="$macos_dir/PenPadReceiver"
icon="$repo_dir/ios/PenPad/Assets.xcassets/AppIcon.appiconset/PenPad.png"
output="$repo_dir/out/macos"
destination="$output/PenPad.app"
scratch="$(mktemp -d)"
trap 'rm -rf -- "$scratch"' EXIT

app="$scratch/PenPad.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$output"
cp "$source_dir/Info.plist" "$app/Contents/Info.plist"
/usr/bin/plutil -lint "$app/Contents/Info.plist"

sdk="$(xcrun --sdk macosx --show-sdk-path)"
for arch in x86_64 arm64; do
    xcrun --sdk macosx swiftc -parse-as-library -O -swift-version 5 \
        -sdk "$sdk" -target "$arch-apple-macosx15.0" "$source_dir"/*.swift \
        -o "$scratch/PenPadReceiver-$arch"
done

binary="$app/Contents/MacOS/PenPadReceiver"
xcrun lipo -create "$scratch/PenPadReceiver-x86_64" "$scratch/PenPadReceiver-arm64" -output "$binary"
xcrun lipo -verify_arch x86_64 arm64 "$binary"

iconset="$scratch/PenPad.iconset"
mkdir "$iconset"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" "$icon" --out "$iconset/icon_${size}x${size}.png" >/dev/null
    sips -z "$((size * 2))" "$((size * 2))" "$icon" --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$iconset" -o "$app/Contents/Resources/PenPad.icns"

signer="${PENPAD_CODESIGN_IDENTITY:--}"
if [[ "$signer" == "-" ]]; then
    codesign --force --sign - "$app"
else
    codesign --force --options runtime --timestamp --sign "$signer" "$app"
fi
codesign --verify --strict "$app"

# Replace the previous bundle produced by this script.
if [[ -d "$destination" ]]; then
    mv "$destination" "$scratch/previous.app"
    if ! mv "$app" "$destination"; then
        mv "$scratch/previous.app" "$destination"
        exit 1
    fi
else
    mv "$app" "$destination"
fi
xcrun lipo -archs "$destination/Contents/MacOS/PenPadReceiver"
printf '%s\n' "$destination"
