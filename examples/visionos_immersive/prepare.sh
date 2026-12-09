#!/bin/sh
# Makes what the Xcode project links and embeds, under vendor/ (not kept in git):
#  - Flutter.framework: the iOS-simulator engine, arm64 slice, its Mach-O
#    platform rewritten to visionOS-simulator (the linker and dyld refuse an
#    iOS one in a visionOS process; the code itself loads and runs);
#  - App.framework: the Dart scene as the debug engine reads it
#    (flutter_assets with kernel_blob.bin) and a stub binary built for visionOS.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
flutter_bin=$(dirname "$(command -v flutter)")
engine="$flutter_bin/cache/artifacts/engine/ios/Flutter.xcframework/ios-arm64_x86_64-simulator/Flutter.framework"
vendor="$here/vendor"
rm -rf "$vendor" && mkdir -p "$vendor"

/bin/cp -R "$engine" "$vendor/Flutter.framework"
fw="$vendor/Flutter.framework"
/usr/bin/lipo -thin arm64 "$fw/Flutter" -output "$vendor/Flutter.arm64"
/usr/bin/xcrun vtool -set-build-version visionossim 2.0 27.0 -replace -output "$fw/Flutter" "$vendor/Flutter.arm64"
/bin/rm -f "$vendor/Flutter.arm64"
/usr/bin/codesign -fs - "$fw" >/dev/null 2>&1

(cd "$here/dart" && flutter build bundle --debug >/dev/null)
app="$vendor/App.framework"
mkdir -p "$app"
/bin/cp -R "$here/dart/build/flutter_assets" "$app/flutter_assets"
echo "" | xcrun --sdk xrsimulator clang -target arm64-apple-xros2.0-simulator -x c - -dynamiclib -install_name @rpath/App.framework/App -o "$app/App"
/usr/libexec/PlistBuddy -c "Add :CFBundleIdentifier string io.flutter.flutter.app" -c "Add :CFBundleExecutable string App" -c "Add :CFBundlePackageType string FMWK" -c "Add :CFBundleName string App" -c "Add :CFBundleVersion string 1" -c "Add :CFBundleShortVersionString string 1.0" -c "Add :MinimumOSVersion string 2.0" "$app/Info.plist" >/dev/null
/usr/bin/codesign -fs - "$app" >/dev/null 2>&1
echo "vendor ready: $vendor"
