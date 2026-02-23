#!/bin/bash
set -euo pipefail

# Build, sign, notarize, and package scrnr for GitHub Releases
# Usage: ./scripts/release.sh [version]
# Example: ./scripts/release.sh 1.0.0

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$REPO_ROOT"

CONFIG_FILE="$REPO_ROOT/.secrets/release.env"

if [ ! -f "$CONFIG_FILE" ]; then
    echo "Error: release config not found: $CONFIG_FILE" >&2
    echo "Create it with SIGN_IDENTITY_SHA1, TEAM_ID, and NOTARY_PROFILE." >&2
    exit 1
fi

source "$CONFIG_FILE"

require_var() {
    local var_name="$1"
    if [ -z "${!var_name:-}" ]; then
        echo "Error: $var_name is required in $CONFIG_FILE" >&2
        exit 1
    fi
}

require_var SIGN_IDENTITY_SHA1
require_var TEAM_ID
require_var NOTARY_PROFILE

# Version from argument, or prompt
VERSION="${1:-}"
if [ -z "$VERSION" ]; then
    echo -n "Version (e.g. 1.0.0): "
    read -r VERSION
fi

if [ -z "$VERSION" ]; then
    echo "Error: version required" >&2
    exit 1
fi

if ! [[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "Error: version must be semver (e.g. 1.0.0), got: $VERSION" >&2
    exit 1
fi

# ── Pre-flight checks ────────────────────────────────────
BRANCH="$(git rev-parse --abbrev-ref HEAD)"
if [ "$BRANCH" != "main" ]; then
    echo "Error: releases must be cut from main (currently on $BRANCH)" >&2
    exit 1
fi

if ! git diff --quiet || ! git diff --cached --quiet; then
    echo "Error: uncommitted changes — commit or stash before releasing" >&2
    exit 1
fi

TAG="v${VERSION}"
APP_NAME="scrnr"
BUILD_DIR="/tmp/scrnr-build"
DMG_NAME="${APP_NAME}-${VERSION}-mac.dmg"

# ── Build ───────────────────────────────────────────────────
echo "==> Building ${APP_NAME} ${VERSION} (Release)..."
xcodebuild -project "${APP_NAME}.xcodeproj" \
    -scheme "$APP_NAME" \
    -configuration Release \
    -derivedDataPath "$BUILD_DIR" \
    clean build \
    MARKETING_VERSION="$VERSION" \
    CODE_SIGN_STYLE=Manual \
    CODE_SIGN_IDENTITY="$SIGN_IDENTITY_SHA1" \
    DEVELOPMENT_TEAM="$TEAM_ID" \
    OTHER_CODE_SIGN_FLAGS="--timestamp" \
    CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO \
    2>&1 | tail -5

APP_PATH="$BUILD_DIR/Build/Products/Release/${APP_NAME}.app"
if [ ! -d "$APP_PATH" ]; then
    echo "Error: build failed — ${APP_PATH} not found" >&2
    exit 1
fi

# ── Verify signature ───────────────────────────────────────
echo "==> Verifying code signature..."
codesign --verify --deep --strict "$APP_PATH" 2>&1
codesign -dvv "$APP_PATH" 2>&1 | grep "Authority"

# ── Create DMG ────────────────────────────────────────────
echo "==> Creating ${DMG_NAME}..."
STAGING_DIR="$BUILD_DIR/dmg-staging"
rm -rf "$STAGING_DIR"
mkdir -p "$STAGING_DIR"
cp -R "$APP_PATH" "$STAGING_DIR/"

rm -f "$REPO_ROOT/$DMG_NAME"
create-dmg \
    --volname "$APP_NAME" \
    --window-pos 200 120 \
    --window-size 600 400 \
    --icon-size 128 \
    --icon "${APP_NAME}.app" 150 190 \
    --app-drop-link 450 190 \
    --background "$REPO_ROOT/assets/dmg-background.png" \
    --no-internet-enable \
    --codesign "$SIGN_IDENTITY_SHA1" \
    "$REPO_ROOT/$DMG_NAME" \
    "$STAGING_DIR"

# ── Notarize ───────────────────────────────────────────────
echo "==> Submitting DMG for notarization with keychain profile ${NOTARY_PROFILE}..."
xcrun notarytool submit "$REPO_ROOT/$DMG_NAME" \
    --keychain-profile "$NOTARY_PROFILE" \
    --wait

# ── Staple ─────────────────────────────────────────────────
echo "==> Stapling notarization ticket to DMG..."
xcrun stapler staple "$REPO_ROOT/$DMG_NAME"

SIZE=$(du -h "$REPO_ROOT/$DMG_NAME" | cut -f1 | xargs)
echo ""
echo "==> Done: ${DMG_NAME} (${SIZE})"
echo "    Signed, notarized, and stapled."
echo ""
echo "Next steps:"
echo "  git tag ${TAG} && git push origin main ${TAG}"
echo "  gh release create ${TAG} ${DMG_NAME} --title \"${APP_NAME} ${VERSION}\" --notes \"Release ${VERSION}\""
echo ""
echo "Or create the release manually at:"
echo "  https://github.com/err2x/scrnr/releases/new?tag=${TAG}"
