#!/bin/bash
# Makes a release on this Mac.
#
#   scripts/release.sh 1.2.0            bump the version, build the zip, commit and tag
#   scripts/release.sh 1.2.0 --publish  the same, then push and create the GitHub release
#
# Running --publish again on an already tagged commit just builds and publishes it.
# Releases are built here, not on GitHub Actions: GitHub's hosted Mac runners are often
# unavailable, and this is the same universal build users would get anyway.
set -euo pipefail

VERSION="${1:-}"
PUBLISH="${2:-}"
if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || [[ -n "$PUBLISH" && "$PUBLISH" != "--publish" ]]; then
    echo "Usage: $0 <version, e.g. 1.2.0> [--publish]" >&2
    exit 1
fi

cd "$(dirname "$0")/.."
PLIST="Info.plist"
ZIP="dist/Taskline-$VERSION.zip"

if ! grep -q "^## \[$VERSION\]" CHANGELOG.md; then
    echo "CHANGELOG.md has no \"## [$VERSION]\" section yet. Add one first." >&2
    exit 1
fi

if git rev-parse -q --verify "refs/tags/v$VERSION" >/dev/null; then
    if [[ "$PUBLISH" != "--publish" || "$(git rev-parse "v$VERSION^{commit}")" != "$(git rev-parse HEAD)" ]]; then
        echo "Tag v$VERSION already exists." >&2
        exit 1
    fi
    echo "• v$VERSION is already tagged here: building and publishing it"
    make clean >/dev/null
    make dist
else
    if [[ -n "$(git status --porcelain)" ]]; then
        echo "Commit or stash your changes first." >&2
        exit 1
    fi
    CURRENT="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PLIST")"
    if [[ "$CURRENT" != "$VERSION" ]]; then
        BUILD="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$PLIST")"
        /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$PLIST"
        /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $((BUILD + 1))" "$PLIST"
    fi
    echo "• Version $VERSION (build $(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$PLIST"))"
    make clean >/dev/null
    make dist
    git add -A
    git commit -qm "Release $VERSION" || true
    git tag "v$VERSION"
fi

if [[ "$PUBLISH" != "--publish" ]]; then
    echo
    echo "Ready. To publish: $0 $VERSION --publish"
    exit 0
fi

# Uses the GitHub CLI's login, so the push goes to the same account as `gh release`.
git -c credential.helper= -c 'credential.helper=!gh auth git-credential' push
git -c credential.helper= -c 'credential.helper=!gh auth git-credential' push origin "v$VERSION"
NOTES="$(mktemp)"
awk "/^## \\[${VERSION}\\]/{f=1;next} /^## \\[/{f=0} f" CHANGELOG.md > "$NOTES"
gh release create "v$VERSION" "$ZIP" --title "Taskline $VERSION" --notes-file "$NOTES"
rm -f "$NOTES"
echo "✅ Published Taskline $VERSION"
if [[ -x ../homebrew-tap/update.sh ]]; then
    echo "Next, update Homebrew: (cd ../homebrew-tap && ./update.sh taskline && git commit -qam 'Taskline $VERSION' && git push)"
fi
