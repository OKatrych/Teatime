#!/bin/bash
# Builds build/Teatime.app. Use `./build.sh icon` to redraw the app icon first.
set -euo pipefail
cd "$(dirname "$0")"

if [[ "${1:-}" == icon ]]; then
    work=$(mktemp -d)
    trap 'rm -rf "$work"' EXIT
    swift run teatime-art icon "$work"
    iconutil -c icns "$work/AppIcon.iconset" -o Resources/AppIcon.icns
fi

# A separate folder, so this can run at the same time as `swift test`.
# macOS 26 still runs on Intel, so build for both.
release=(-c release --product Teatime --scratch-path .build/app --arch arm64 --arch x86_64)
swift build "${release[@]}"
app=build/Teatime.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build "${release[@]}" --show-bin-path)/Teatime" "$app/Contents/MacOS/"
cp Resources/Info.plist "$app/Contents/"
cp Resources/AppIcon.icns "$app/Contents/Resources/"
codesign --force --options runtime --timestamp --sign "${SIGN_IDENTITY:--}" "$app"
echo "Built $app"
