#!/bin/bash
# Prepares a release: bumps the version in Info.plist, checks the CHANGELOG,
# builds the release zip and commits. Pushing the tag makes GitHub Actions
# build the app and publish the release with the CHANGELOG notes.
#
# Usage: scripts/release.sh 1.2.0
set -euo pipefail

VERSION="${1:-}"
if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "Usage: $0 <version, e.g. 1.2.0>" >&2
    exit 1
fi

cd "$(dirname "$0")/.."
PLIST="Info.plist"

if ! grep -q "^## \[$VERSION\]" CHANGELOG.md; then
    echo "CHANGELOG.md has no \"## [$VERSION]\" section yet. Add one first." >&2
    exit 1
fi
if git rev-parse -q --verify "refs/tags/v$VERSION" >/dev/null; then
    echo "Tag v$VERSION already exists." >&2
    exit 1
fi

CURRENT="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PLIST")"
if [[ "$CURRENT" != "$VERSION" ]]; then
    BUILD="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$PLIST")"
    /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$PLIST"
    /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $((BUILD + 1))" "$PLIST"
fi
echo "• Version $VERSION (build $(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$PLIST"))"

make dist

git add -A
git commit -m "Release $VERSION" || true
git tag "v$VERSION"

echo
echo "Ready. To publish:"
echo "  git push && git push origin v$VERSION"
