#!/bin/bash
# Publishes the version in Resources/Info.plist: tests, builds, notarizes, creates the GitHub
# release and updates the Homebrew cask. The release notes are the section of that version in
# CHANGELOG.md. .github/workflows/release.yml runs this script on GitHub.
#
# One-time setup, to run it on your own Mac:
#   1. Xcode > Settings > Accounts > Manage Certificates > + > Developer ID Application
#   2. xcrun notarytool store-credentials teatime
set -euo pipefail
cd "$(dirname "$0")"

version=$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)
app=build/Teatime.app
zip=build/Teatime-$version.zip

git fetch -q origin main
if [[ -n $(git status --porcelain) || $(git rev-parse HEAD) != $(git rev-parse origin/main) ]]; then
    echo "Commit and push everything to main first." >&2
    exit 1
fi
if gh release view "v$version" >/dev/null 2>&1; then
    echo "$version is already released. Raise CFBundleShortVersionString in Resources/Info.plist." >&2
    exit 1
fi
notes=$(awk -v v="$version" '/^## /{on = ($2 "" == v); next} on' CHANGELOG.md)
if [[ -z $notes ]]; then
    echo "CHANGELOG.md has no text for $version." >&2
    exit 1
fi
# Before anything is published, so a problem here can't leave a release without its cask.
tap=$(mktemp -d)
trap 'rm -rf "$tap"' EXIT
git clone -q git@github.com:OKatrych/homebrew-tap.git "$tap"

swift test
SIGN_IDENTITY="${SIGN_IDENTITY:-Developer ID Application}" ./build.sh

# Without extended attributes, which plain `unzip` would turn into files that break the signature.
pack() { rm -f "$zip"; ditto -c -k --norsrc --noextattr --keepParent "$app" "$zip"; }
pack
notary=(--keychain-profile teatime)
if [[ -n ${NOTARY_KEY:-} ]]; then
    notary=(--key "$NOTARY_KEY" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER")
fi
xcrun notarytool submit "$zip" "${notary[@]}" --wait
xcrun stapler staple "$app"
spctl --assess --type execute "$app"
pack  # Again, now with the notarization ticket inside, so the first launch works offline.

gh release create "v$version" "$zip" --title "Teatime $version" --target "$(git rev-parse HEAD)" --notes "$notes"

sha=$(shasum -a 256 "$zip" | cut -d' ' -f1)
sed -i '' -e "s/^  version .*/  version \"$version\"/" -e "s/^  sha256 .*/  sha256 \"$sha\"/" "$tap/Casks/teatime.rb"
git -C "$tap" commit -qam "Update teatime to $version"
git -C "$tap" push -q
echo "Released $version"
