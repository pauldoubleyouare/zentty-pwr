#!/usr/bin/env bash
# Install the Release build to /Applications/Zentty-PWR.app, signed with a
# stable local identity.
#
# Why the signing matters: macOS keys TCC permission grants (Desktop, Documents,
# Downloads, Full Disk Access, Accessibility) to the app's code signature. An
# ad-hoc signature has no stable identity, so every rebuild produces a new
# signature and macOS re-prompts for every permission. Signing with the same
# self-signed certificate each time keeps one identity across rebuilds, so the
# grants stick.
#
# One-time setup: create a self-signed code-signing certificate named
# "Zentty PWR Local" in Keychain Access (Certificate Assistant > Create a
# Certificate, Identity Type "Self Signed Root", Certificate Type "Code
# Signing"). Override the name with SIGN_IDENTITY if you use a different one.
#
# Pass an app bundle as $1 to sign that instead of the Release build, which is
# how an already-installed ad-hoc app gets adopted without a rebuild.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SIGN_IDENTITY="${SIGN_IDENTITY:-Zentty PWR Local}"
DEST="/Applications/Zentty-PWR.app"
SRC="${1:-$ROOT/build/Build/Products/Release/Zentty.app}"
ENTITLEMENTS="$ROOT/Zentty/Zentty.entitlements"

[ -d "$SRC" ] || { echo "no app bundle at $SRC, run xcodebuild first" >&2; exit 1; }

if ! security find-identity -p codesigning | grep -qF "$SIGN_IDENTITY"; then
  echo "code-signing identity \"$SIGN_IDENTITY\" not found." >&2
  echo "Create it in Keychain Access (see the header of this script), or set SIGN_IDENTITY." >&2
  exit 1
fi

TMP="$(mktemp -d)"
STAGE="$TMP/Zentty-PWR.app"
trap 'rm -rf "$TMP"' EXIT

# Sign a staged copy so a running app is never modified in place.
# No hardened runtime: these builds are not notarized, and enabling it on a
# build that was not compiled for it can block launch.
cp -R "$SRC" "$STAGE"
codesign --force --deep --sign "$SIGN_IDENTITY" --entitlements "$ENTITLEMENTS" "$STAGE"
codesign --verify --deep --strict "$STAGE"

# Keep the rollback OUTSIDE /Applications. A backup left beside the new app
# carries the same bundle id, and `open -b be.zenjoy.zentty` will resolve the id
# to the stale copy and relaunch the build you just replaced, with no error and
# no sign anything is wrong.
BACKUP_DIR="${BACKUP_DIR:-$HOME/.nova/backups}"
if [ -d "$DEST" ]; then
  version="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$DEST/Contents/Info.plist" 2>/dev/null || echo previous)"
  mkdir -p "$BACKUP_DIR"
  rm -rf "$BACKUP_DIR/Zentty-PWR-$version.app"
  mv "$DEST" "$BACKUP_DIR/Zentty-PWR-$version.app"
  echo "previous build kept at $BACKUP_DIR/Zentty-PWR-$version.app"
fi
cp -R "$STAGE" "$DEST"

echo "installed $DEST"
codesign -dv "$DEST" 2>&1 | grep -E 'Identifier|Authority|Signature'
echo
echo "Quit and relaunch Zentty BY PATH (open -a \"$DEST\"), not by bundle id."
echo "Approve each permission prompt once; they persist from now on."
