#!/bin/bash
# Publish a release: bump VERSION, build and sign with "EdgePad Dev", zip, point the cask at
# it, commit, tag, push, and create the GitHub release the in-app updater and brew read.
#   scripts/release.sh [patch|minor|major] ["notes"]     default patch
# Installed copies only accept a release signed by the same certificate as themselves.
set -euo pipefail
cd "$(dirname "$0")/.."
part="${1:-patch}"; notes="${2:-}"
[ "$(git rev-parse --abbrev-ref HEAD)" = main ] || { echo "release: run on main" >&2; exit 1; }
[ -z "$(git status --porcelain)" ] || { echo "release: commit or stash changes first" >&2; exit 1; }
command -v uv >/dev/null || { echo "release: needs uv (brew install uv) for the disk image" >&2; exit 1; }
security find-identity -v -p codesigning | grep -q '"EdgePad Dev"' \
  || { echo "release: no \"EdgePad Dev\" identity (scripts/make-signing-identity.sh)" >&2; exit 1; }

scripts/test.sh >/dev/null 2>&1 || { echo "release: tests fail (scripts/test.sh)" >&2; exit 1; }

IFS=. read -r ma mi pa < VERSION
case "$part" in
  major) ma=$((ma + 1)); mi=0; pa=0 ;;
  minor) mi=$((mi + 1)); pa=0 ;;
  patch) pa=$((pa + 1)) ;;
  keep) ;;   # release the version already in VERSION (the first release)
  *) echo "usage: scripts/release.sh [patch|minor|major|keep] [notes]" >&2; exit 2 ;;
esac
version="$ma.$mi.$pa"
echo "$version" > VERSION

SIGN_ID="EdgePad Dev" ./build-app.sh
codesign --verify --deep --strict build/EdgePad.app
sig="$(codesign -dvv build/EdgePad.app 2>&1)"
grep -qx 'Authority=EdgePad Dev' <<<"$sig" || { echo "release: build isn't signed by EdgePad Dev" >&2; exit 1; }
zip="build/EdgePad-$version.zip"
rm -f "$zip"
ditto -c -k --norsrc --keepParent build/EdgePad.app "$zip"
sha="$(shasum -a 256 "$zip" | cut -d' ' -f1)"
# A drag-to-Applications disk image as well (the updater and brew use the zip). Needs uv.
dmg="build/EdgePad-$version.dmg"
rm -f "$dmg"
uv run --quiet --with dmgbuild dmgbuild -s scripts/dmg-settings.py -D app=build/EdgePad.app "EdgePad" "$dmg"
codesign --force --sign "EdgePad Dev" "$dmg"

/usr/bin/sed -i '' -e "s/^  version \".*\"/  version \"$version\"/" -e "s/^  sha256 \".*\"/  sha256 \"$sha\"/" Casks/edgepad.rb
git add VERSION Casks/edgepad.rb
git commit -q -m "Release v$version"
git tag "v$version"
git push -q origin main "v$version"
body="${notes:-EdgePad $version}

## Install

**Homebrew**
\`\`\`
brew tap sbaillar/edgepad https://github.com/sbaillar/edgePad
brew trust sbaillar/edgepad
brew install --cask edgepad
\`\`\`

**Download:** \`EdgePad-$version.dmg\` (drag EdgePad to Applications) or \`EdgePad-$version.zip\`.

EdgePad isn't notarized: on first launch choose System Settings → Privacy & Security → **Open Anyway**, then allow it under **Accessibility**. After that it updates itself.

SHA-256 (zip): \`$sha\`"
gh release create "v$version" "$zip" "$dmg" --repo sbaillar/edgePad --title "EdgePad $version" --notes "$body"
echo "Released v$version ($sha)"
