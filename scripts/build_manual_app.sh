#!/bin/bash
# build_manual_app.sh <output .app path> [--verify-only]
#
# Builds Harness + HarnessKernelPilot and hand-assembles a .app bundle WITHOUT using
# scripts/package_release.sh (untouched, unused by this script). Exists because 2026-12-28:
# every manual .app assembled by hand this session (including the daily-use build,
# outputs/Harness-manual-main-ba5469d.app) was missing SwiftPM's generated resource
# bundle(s) under .build/debug/*.bundle -- NSBundle.module's generated accessor
# (resource_bundle_accessor.swift) fatalError()s the instant it can't find its own
# bundle, crashing Harness before any window opens. See
# eval/coverage-audit-20261227/DAILY-USE-APP-CRASH-FIX-AND-GUI-ACCESS-BLOCKER-20261228.md.
#
# This script makes that omission structurally impossible to repeat: it copies every
# *.bundle SwiftPM generated (not just the one known today, so a future target's own
# resource bundle is included automatically), then verifies the assembled .app's bundle
# set exactly matches .build/debug's -- exiting non-zero (failing the assembly, not
# silently shipping a broken .app) if anything is missing.
#
# --verify-only <path>: skip the build/assembly, only run the bundle-presence check
# against an EXISTING .app (read-only). Use this to check a currently running app's
# bundle (e.g. one already launched) without rebuilding over it and risking a second
# instance or disturbing the live process.
set -euo pipefail

REPO_ROOT="$(git rev-parse --show-toplevel)"
cd "$REPO_ROOT"

VERIFY_ONLY=0
OUT_APP=""
for arg in "$@"; do
  case "$arg" in
    --verify-only) VERIFY_ONLY=1 ;;
    *) OUT_APP="$arg" ;;
  esac
done
if [ -z "$OUT_APP" ]; then
  echo "usage: build_manual_app.sh <output .app path> [--verify-only]" >&2
  exit 2
fi

verify_bundles() {
  local app="$1"
  local source_bundles assembled_bundles
  source_bundles="$(find -L .build/debug -maxdepth 1 -name '*.bundle' -exec basename {} \; | sort)"
  assembled_bundles="$(find "$app/Contents/Resources" -maxdepth 1 -name '*.bundle' -exec basename {} \; 2>/dev/null | sort)"
  if [ "$source_bundles" != "$assembled_bundles" ]; then
    echo "FAIL: resource bundle mismatch in $app -- missing a Bundle.module dependency that will crash Harness on launch (2026-12-28 incident)." >&2
    echo "expected (.build/debug):        $source_bundles" >&2
    echo "found (Contents/Resources):     $assembled_bundles" >&2
    return 1
  fi
  echo "OK: $app's resource bundles match .build/debug exactly: ${assembled_bundles:-(none required)}"
  return 0
}

if [ "$VERIFY_ONLY" = "1" ]; then
  verify_bundles "$OUT_APP"
  exit $?
fi

echo "building Harness + HarnessKernelPilot..."
swift build --product Harness --product HarnessKernelPilot

rm -rf "$OUT_APP"
mkdir -p "$OUT_APP/Contents/MacOS" "$OUT_APP/Contents/Resources"
cp .build/debug/Harness "$OUT_APP/Contents/MacOS/Harness"
cp -R Sources/HarnessApp/Resources/. "$OUT_APP/Contents/Resources/"

BUNDLE_COUNT=0
while IFS= read -r bundle; do
  [ -n "$bundle" ] || continue
  cp -R "$bundle" "$OUT_APP/Contents/Resources/"
  BUNDLE_COUNT=$((BUNDLE_COUNT + 1))
done < <(find -L .build/debug -maxdepth 1 -name '*.bundle')

HEAD_SHORT="$(git rev-parse --short HEAD)"
HEAD_FULL="$(git rev-parse HEAD)"
TODAY="$(date +%Y%m%d)"
cat > "$OUT_APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleDevelopmentRegion</key>
	<string>ja</string>
	<key>CFBundleDisplayName</key>
	<string>Local Factory</string>
	<key>CFBundleExecutable</key>
	<string>Harness</string>
	<key>CFBundleIconFile</key>
	<string>AppIcon</string>
	<key>CFBundleIdentifier</key>
	<string>local.harness.creation-studio</string>
	<key>CFBundleInfoDictionaryVersion</key>
	<string>6.0</string>
	<key>CFBundleName</key>
	<string>Local Factory</string>
	<key>CFBundlePackageType</key>
	<string>APPL</string>
	<key>CFBundleShortVersionString</key>
	<string>0.0.0-manual-${HEAD_SHORT}</string>
	<key>CFBundleVersion</key>
	<string>manual-${HEAD_FULL}-${TODAY}</string>
	<key>LSMinimumSystemVersion</key>
	<string>14.0</string>
	<key>NSAppTransportSecurity</key>
	<dict>
		<key>NSAllowsLocalNetworking</key>
		<true/>
	</dict>
	<key>NSBonjourServices</key>
	<array>
		<string>_harness-remote._tcp</string>
		<string>_lfagent._tcp</string>
		<string>_lfagent-pair._tcp</string>
	</array>
	<key>NSHighResolutionCapable</key>
	<true/>
	<key>NSLocalNetworkUsageDescription</key>
	<string>つないだiPhoneから、制作指示やエージェントへの依頼を受け付けるために使います。</string>
	<key>NSMicrophoneUsageDescription</key>
	<string>話した内容をMac上だけで文字にし、音声入力または会話に使います。録音は保存しません。</string>
</dict>
</plist>
PLIST

verify_bundles "$OUT_APP"
echo "assembled: $OUT_APP ($BUNDLE_COUNT resource bundle(s) copied)"
