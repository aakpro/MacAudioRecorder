#!/usr/bin/env bash
# Static checks on a built app. Usage: Scripts/verify_app.sh <app> <version>
set -uo pipefail
APP=${1:?app path}
VERSION=${2:?version}
BIN="$APP/Contents/MacOS/InternalSoundRecorder"
PLIST="$APP/Contents/Info.plist"
BAD=0
bad() { echo "  app check FAIL: $*"; BAD=1; }
plist() { /usr/libexec/PlistBuddy -c "Print :$1" "$PLIST" 2>/dev/null; }

codesign --verify --deep --strict "$APP" 2>/dev/null || bad "signature"
[ "$(plist CFBundleShortVersionString)" = "$VERSION" ] || bad "CFBundleShortVersionString is $(plist CFBundleShortVersionString)"
[ "$(plist CFBundleVersion)" = "$VERSION" ] || bad "CFBundleVersion is $(plist CFBundleVersion)"
[ "$(plist LSMinimumSystemVersion)" = "14.0" ] || bad "LSMinimumSystemVersion is $(plist LSMinimumSystemVersion)"
[ "$(plist CFBundleIdentifier)" = "com.internalsoundrecorder.app" ] || bad "bundle identifier"
for arch in arm64 x86_64; do
    lipo "$BIN" -verify_arch "$arch" 2>/dev/null || { bad "missing $arch"; continue; }
    min=$(vtool -arch "$arch" -show-build "$BIN" | awk '/minos/{print $2; exit}')
    [ "$min" = "14.0" ] || bad "$arch minimum macOS is $min"
    # A framework that does not exist on macOS 14 must be linked weakly, or the app crashes at launch there.
    otool -arch "$arch" -l "$BIN" | awk '/^ *cmd /{c=$2} /^ *name .*FoundationModels/{print c}' | grep -qx LC_LOAD_DYLIB && bad "$arch links FoundationModels strongly"
done
exit $BAD
