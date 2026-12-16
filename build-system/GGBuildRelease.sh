#!/bin/bash
# Build a distribution-signed Spygram IPA for TestFlight (release_arm64).
#
#   build-system/GGBuildRelease.sh <buildNumber> [extra Make.py args...]
#
# Config:  build-system/ghostgram-configuration.json (gitignored keys, see GGBuild.sh).
# Signing: build-system/ghostgram-codesigning/{certs,profiles} — App Store distribution
#          certificate (.p12, empty password, as Make.py imports it) and profiles for
#          org.spygram.app and its extensions. Gitignored; never commit it.
# Output:  build-output/ipa/Spygram.ipa
#
# The build number must be higher than any build already uploaded for this version.

set -uo pipefail
cd "$(dirname "$0")/.."

BUILD_NUMBER="${1:-}"
[ -n "$BUILD_NUMBER" ] || { echo "usage: $0 <buildNumber> [extra Make.py args...]" >&2; exit 2; }
shift

CONFIG="build-system/ghostgram-configuration.json"
CODESIGN="build-system/ghostgram-codesigning"
OUTPUT_DIR="build-output/ipa"
[ -f "$CONFIG" ] || { echo "ERROR: $CONFIG is missing." >&2; exit 1; }
[ -d "$CODESIGN/certs" ] && [ -d "$CODESIGN/profiles" ] || { echo "ERROR: $CODESIGN/{certs,profiles} is missing." >&2; exit 1; }

LOG="${GG_BUILD_LOG:-/tmp/gg-build-release.log}"
echo "config     : $CONFIG"
echo "signing    : $CODESIGN"
echo "build      : $BUILD_NUMBER (release_arm64)"
echo "log        : $LOG"
echo

build-system/GGXcodeConfig.sh || exit 1
# Patches inside submodules (rules_apple, tgcalls) — same as GGBuild.sh.
GG_PATCHES_ONLY=1 build-system/GGBuild.sh || exit 1

mkdir -p "$OUTPUT_DIR"
# Keep the local Bazel disk cache bounded (~25 GiB). It only holds reusable action results;
# pruning its oldest files never touches the output base or the incremental build state.
python3 build-system/GGTrimBazelCache.py --max-gb 25 || true
python3 build-system/Make/Make.py --overrideXcodeVersion \
    --cacheDir ~/telegram-bazel-cache \
    build \
    --configurationPath "$CONFIG" \
    --codesigningInformationPath "$CODESIGN" \
    --buildNumber="$BUILD_NUMBER" --configuration=release_arm64 \
    --outputBuildArtifactsPath "$OUTPUT_DIR" \
    "$@" 2>&1 | tee "$LOG"

status=${PIPESTATUS[0]}
python3 build-system/GGTrimBazelCache.py --max-gb 25 || true
echo
if [ "$status" = "0" ] && [ -f "$OUTPUT_DIR/Telegram.ipa" ]; then
    mv -f "$OUTPUT_DIR/Telegram.ipa" "$OUTPUT_DIR/Spygram.ipa"
    echo "BUILD OK: $OUTPUT_DIR/Spygram.ipa"
else
    echo "BUILD FAILED (exit $status) — errors:"
    grep -E "^ERROR:|error: " "$LOG" | head -20
    [ "$status" = "0" ] && status=1
fi
exit "$status"
