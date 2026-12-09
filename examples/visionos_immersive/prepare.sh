#!/bin/sh
# Makes what the Xcode project links and embeds, under vendor/ (not kept in git):
#  - Flutter.framework: the iOS-simulator engine, arm64 slice, its Mach-O
#    platform rewritten to visionOS-simulator (the linker and dyld refuse an
#    iOS one in a visionOS process; the code itself loads and runs);
#  - App.framework: the Dart scene as the debug engine reads it
#    (flutter_assets with kernel_blob.bin) and a stub binary built for visionOS.
#    The kernel is compiled by Flutter's frontend server itself, as
#    `flutter build bundle` would, but with no native assets: the scene
#    depends on flutter3d_wgpu, whose hook builds nothing for visionOS, so
#    its @Native functions resolve against the app's own symbols. The rest
#    of flutter_assets comes from a bundle of an empty program;
#  - wgpu-native for the device and the simulator, built by cargo from the
#    pinned release's source with flutter3d's edits
#    (packages/flutter3d_wgpu/tool/build_wgpu_native_visionos.dart), kept
#    between runs: the first build takes minutes.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
flutter_bin=$(dirname "$(command -v flutter)")
engine="$flutter_bin/cache/artifacts/engine/ios/Flutter.xcframework/ios-arm64_x86_64-simulator/Flutter.framework"
vendor="$here/vendor"
mkdir -p "$vendor"
rm -rf "$vendor/Flutter.framework" "$vendor/App.framework"

# Only the simulator unless F3D_DEVICE=1: a device build is a second
# compile of wgpu-native.
wgpu_targets="visionos-aarch64-simulator"
if [ "${F3D_DEVICE:-0}" = 1 ]; then wgpu_targets="$wgpu_targets visionos-aarch64"; fi
(cd "$here/../../packages/flutter3d_wgpu" && dart run tool/build_wgpu_native_visionos.dart "$vendor" $wgpu_targets)

/bin/cp -R "$engine" "$vendor/Flutter.framework"
fw="$vendor/Flutter.framework"
/usr/bin/lipo -thin arm64 "$fw/Flutter" -output "$vendor/Flutter.arm64"
/usr/bin/xcrun vtool -set-build-version visionossim 2.0 27.0 -replace -output "$fw/Flutter" "$vendor/Flutter.arm64"
/bin/rm -f "$vendor/Flutter.arm64"
/usr/bin/codesign -fs - "$fw" >/dev/null 2>&1

cache="$flutter_bin/cache"
(cd "$here/dart" && flutter pub get >/dev/null)
stub="$vendor/stub"
rm -rf "$stub"
mkdir -p "$stub/lib"
printf 'name: stub\nenvironment:\n  sdk: ^3.14.0\nflutter: {}\n' >"$stub/pubspec.yaml"
printf 'void main() {}\n' >"$stub/lib/main.dart"
(cd "$stub" && flutter build bundle --debug >/dev/null)
"$cache/dart-sdk/bin/dartaotruntime" "$cache/dart-sdk/bin/snapshots/frontend_server_aot.dart.snapshot" \
  --sdk-root "$cache/artifacts/engine/common/flutter_patched_sdk/" \
  --target=flutter --no-print-incremental-dependencies \
  -Ddart.vm.profile=false -Ddart.vm.product=false --enable-asserts \
  --packages "$here/dart/.dart_tool/package_config.json" \
  --output-dill "$vendor/scene.dill" \
  "$here/dart/lib/main.dart" >/dev/null
app="$vendor/App.framework"
mkdir -p "$app"
/bin/cp -R "$stub/build/flutter_assets" "$app/flutter_assets"
/bin/cp "$vendor/scene.dill" "$app/flutter_assets/kernel_blob.bin"
echo "" | xcrun --sdk xrsimulator clang -target arm64-apple-xros2.0-simulator -x c - -dynamiclib -install_name @rpath/App.framework/App -o "$app/App"
/usr/libexec/PlistBuddy -c "Add :CFBundleIdentifier string io.flutter.flutter.app" -c "Add :CFBundleExecutable string App" -c "Add :CFBundlePackageType string FMWK" -c "Add :CFBundleName string App" -c "Add :CFBundleVersion string 1" -c "Add :CFBundleShortVersionString string 1.0" -c "Add :MinimumOSVersion string 2.0" "$app/Info.plist" >/dev/null
/usr/bin/codesign -fs - "$app" >/dev/null 2>&1
echo "vendor ready: $vendor"
