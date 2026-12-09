#!/usr/bin/env bash
# The CI of the refchain host, `.refchain/ci.yml`, around the scripts every
# other CI runs. One kind per job; the YAML says which runner takes which, and
# `.refchain/README.md` what each runner needs installed.
#
#   Linux, x86-64, no GPU
#     fast             tool/ci.sh --fast, on every push
#     full [PART,…]    tool/ci.sh --no-benchmarks: every suite, the
#                      browsers, Impeller under Xvfb, the shader tables,
#                      the generators; given parts (tool/ci.sh --part),
#                      only those, which is how ci.yml runs it
#     floor            tool/ci.sh --fast on the oldest Flutter SUPPORT.md names
#     flat-dart        tool/flat_dart_check.sh, with no Flutter in sight
#     goldens-cpu [SCENE…]
#                      the golden scenes through the software backend
#     goldens-app APP [ARG…]
#                      an application's `golden` tag (modeller, showcase);
#                      tool/goldens_linux.sh runs it in a container
#     goldens-web B [SCENE…]
#                      the browser golden set of backend B (webgl, webgpu)
#                      in headless Chrome on SwiftShader
#     builds-web       every application tool/build_apps.sh builds for the web
#     desktop-linux    the desktop applications, built for Linux
#     android          the four demos' debug APKs
#     godot            the Godot import check
#     benchmarks       the `benchmark` tag, alone on the machine
#     tapes            the physics tapes' digest column (Linux and Windows)
#     wgpu-lavapipe    the wgpu drawing device and its sidecar through the
#                      contract suite on Vulkan, Mesa's lavapipe (Mesa 26 on)
#     wgpu-multiview   wgpu-native built with multiview from its source (cargo,
#                      libclang) and a stereo pair drawn in one pass on Metal
#     goldens-wgpu [SCENE…]
#                      the golden scenes through the wgpu drawing device on
#                      lavapipe (Mesa 26 on), each frame against the set a
#                      Mac's GPU recorded and Impeller's
#     hook-matrix      the physics core's build hook for every target of
#                      tool/hook/targets.dart the runner has a compiler for (also
#                      on Windows and macOS)
#   Windows, x86-64, no GPU
#     windows-native   the native physics suite under MSVC, and the wgpu
#                      sidecar and drawing device on Direct3D 12 through WARP
#     goldens-wgpu-dx12 [SCENE…]
#                      the golden scenes through the wgpu drawing device on
#                      WARP, each frame against the Metal set and Impeller's
#     desktop-windows  the desktop applications, built for Windows
#     windows-angle    the conformance harness through Impeller's OpenGL ES
#                      on ANGLE, Direct3D 11 on WARP
#   macOS, the only GPU
#     gpu              the Impeller and wgpu goldens, the conformance harness and the
#                      sample plugin's checks on WebGL2, WebGPU and Impeller
#     ios              the iOS demos, built without signing
#     pacing           tool/pacing.sh through Impeller
#     android-emulator the conformance harness on a headless Android
#                      emulator, through OpenGL ES on ANGLE over SwiftShader
#                      and through Vulkan on SwiftShader
#
# **The runner's sandbox writes only two places**: the checkout and
# REFCHAIN_TARGET_DIR, a directory per repository that outlives the job (and on
# Windows the step user's own home). The home directory is read only or not
# there at all, the runner's PATH has no Flutter, and `.git` is read only. So
# the SDK is cloned into that directory at the version `.mise.toml` pins,
# once per version, and HOME, PUB_CACHE, TMPDIR and XDG_CONFIG_HOME live
# beside it. The last one matters on its own: the Mac runner's sandbox points
# XDG_CONFIG_HOME at a directory the step cannot write, and Flutter keeps its
# tool_state there, so the gpu job stopped at "Flutter failed to write to a
# file". Nothing here reads the machine's own Flutter: a runner that needed
# it would pass on one machine and fail on the next.
#
# **The tools the jobs need come the same way**: Chrome for Testing, glslang,
# naga, DXC, the glTF validator, Godot, a JDK and the Android SDK are
# downloaded into that directory at pinned versions and held to a SHA-256
# every time they are used, and dart_apitool is activated from pub at a
# pinned version into the job's own pub cache. What cannot be had without
# root (Xvfb, the GTK headers, the C toolchain, Chrome's shared libraries;
# Visual Studio on Windows) the script asks for by name, with the command
# that installs it, before anything is built rather than somewhere in the
# middle of a build.
#
# **Which commits run what is the pipeline's business, not this script's.**
# `.refchain/ci.yml` runs `fast` on every push and the rest in stages whose
# `when: branch` names the branch heads; a skipped stage says so in the
# forge, which a script that exited 0 early never could.
set -euo pipefail
cd "$(dirname "$0")/.."

KIND="${1:?usage: tool/refchain_ci.sh <kind> [argument]; the kinds are in its header}"
ARG="${2:-}"
# Scene names after it, for the golden kinds: `goldens-cpu cube-shadow`, or
# `goldens-web webgl cube-shadow`. A job runs them all.
case "$KIND" in
  goldens-cpu | goldens-wgpu | goldens-wgpu-dx12) SCENES=("${@:2}") ;;
  goldens-web) SCENES=("${@:3}") ;;
  *) SCENES=() ;;
esac
# The runner names that directory REFCHAIN_TARGET_DIR (and links the
# checkout's target/ to it); on Windows it is still CARGO_TARGET_DIR. A
# developer's own run passes CARGO_TARGET_DIR, and a run with neither gets one
# inside the checkout's `.ci/`, which `git clean` keeps, so a job still runs
# there rather than stopping on the first line.
STATE="${CARGO_TARGET_DIR:-${REFCHAIN_TARGET_DIR:-$PWD/.ci/target}}"
export CARGO_TARGET_DIR="$STATE"

die() {
  echo "refchain_ci: $*" >&2
  exit 2
}

case "$(uname -s)" in
  Linux) HOST=linux ;;
  Darwin) HOST=macos ;;
  MINGW* | MSYS* | CYGWIN*) HOST=windows ;;
  *) die "unknown host $(uname -s)" ;;
esac
# The Windows runner hands a `C:\…` path, whose colon splits every PATH
# entry built from it: the SDK's bin went missing behind `C` and flutter was
# "command not found" with the clone in place. Git bash's own form has none.
if [[ "$HOST" == windows ]]; then
  STATE="$(cygpath -u "$STATE")"
fi

case "$KIND" in
  windows-native | desktop-windows | windows-angle | goldens-wgpu-dx12) WANT=windows ;;
  gpu | ios | pacing | android-emulator) WANT=macos ;;
  tapes | hook-matrix) WANT="$HOST" ;;
  *) WANT=linux ;;
esac
if [[ "$HOST" != "$WANT" ]]; then
  # The refchain host also has a cross runner: Linux with
  # REFCHAIN_CI_CROSS=windows, for Rust. It answers to `os: windows` and cannot
  # build a Flutter application for Windows.
  die "$KIND runs on $WANT, and this is $HOST${REFCHAIN_CI_CROSS:+ (a cross runner for $REFCHAIN_CI_CROSS)}"
fi
if [[ "$HOST" == linux && "$(uname -m)" != x86_64 ]]; then
  die "the Linux kinds download x86-64 tools; this machine is $(uname -m)"
fi
if [[ "$HOST" == windows && "$(git config core.autocrlf || true)" == true ]]; then
  # Checked out with CRLF, every tape, fixture and generated file differs
  # from what is committed, and the digests with them.
  die "this checkout converts line endings; on the runner, as an administrator: git config --system core.autocrlf false"
fi

sha256() {
  if command -v sha256sum >/dev/null; then
    sha256sum "$1" | cut -d' ' -f1
  else
    shasum -a 256 "$1" | cut -d' ' -f1
  fi
}

# fetch URL SHA256: the file, downloaded once into the state directory and held
# to its checksum every time it is used. The sums were taken from the files
# the URLs served when they were pinned, and agree with the publisher's own
# where there is one (Adoptium's, the Android repository's).
fetch() {
  local url="$1" sum="$2" file="$STATE/downloads/${1##*/}"
  if [[ ! -f "$file" ]]; then
    mkdir -p "$STATE/downloads"
    curl -fsSL --retry 3 -o "$file.partial" "$url"
    mv "$file.partial" "$file"
  fi
  if [[ "$(sha256 "$file")" != "$sum" ]]; then
    rm -f "$file"
    die "$url does not match its pinned checksum"
  fi
  printf '%s\n' "$file"
}

# unpacked NAME URL SHA256: the archive, unpacked once into tools/NAME.
unpacked() {
  local dir="$STATE/tools/$1" archive
  [[ -d "$dir" ]] && return
  archive="$(fetch "$2" "$3")"
  rm -rf "$dir.partial"
  mkdir -p "$dir.partial"
  case "$archive" in
    *.zip) unzip -q "$archive" -d "$dir.partial" ;;
    *.tar.xz) tar -xJf "$archive" -C "$dir.partial" ;;
    *) tar -xzf "$archive" -C "$dir.partial" ;;
  esac
  mv "$dir.partial" "$dir"
}

# What a Linux job needs from the machine itself, asked for all at once with
# the command that installs it. Only root can, and the runner is not root.
MISSING=()
needs() {
  command -v "$1" >/dev/null || MISSING+=("$2")
}
needs_pkg() {
  pkg-config --exists "$1" 2>/dev/null || MISSING+=("$2")
}
linux_packages() {
  needs git git
  needs curl curl
  needs unzip unzip
  needs xz xz-utils
  needs python3 python3
  # Every kind that runs the workspace's tests or builds runs its native
  # build hooks, which compile C with the host's compiler.
  case "$KIND" in
    flat-dart | godot) ;;
    *) needs clang clang ;;
  esac
  case "$KIND" in
    fast | floor | full | tapes)
      # The native physics suite builds its C tests with AddressSanitizer,
      # whose runtime is a package of its own that `clang` only recommends.
      needs clang clang
      if command -v clang >/dev/null &&
        ! echo 'int main(void) { return 0; }' |
        clang -fsanitize=address -x c - -o "${TMPDIR:-/tmp}/asan-probe" 2>/dev/null; then
        MISSING+=(libclang-rt-dev)
      fi
      ;;
  esac
  case "$KIND" in
    full | goldens-cpu | goldens-wgpu | desktop-linux | tapes)
      needs clang clang
      needs cmake cmake
      needs ninja ninja-build
      needs pkg-config pkg-config
      needs_pkg gtk+-3.0 libgtk-3-dev
      needs_pkg liblzma liblzma-dev
      ;;
  esac
  case "$KIND" in
    full | goldens-cpu | goldens-wgpu)
      needs Xvfb xvfb
      ;;
  esac
  case "$KIND" in
    full | desktop-linux) needs_pkg alsa libasound2-dev ;;
  esac
  if [[ "$KIND" == full ]]; then
    needs ffmpeg ffmpeg
    python3 -c 'import PIL' 2>/dev/null || MISSING+=(python3-pil)
  fi
  if [[ "$KIND" == wgpu-lavapipe || "$KIND" == goldens-wgpu ]]; then
    # wgpu-native loads the Vulkan loader, and the loader finds lavapipe by
    # its ICD manifest.
    [[ -e /usr/lib/x86_64-linux-gnu/libvulkan.so.1 ]] || MISSING+=(libvulkan1)
    compgen -G '/usr/share/vulkan/icd.d/lvp_icd*.json' >/dev/null || MISSING+=(mesa-vulkan-drivers)
  fi
  case "$KIND" in
    full | goldens-web)
      # Chrome for Testing is downloaded; the libraries it links are the
      # system's. One of them stands for the set .refchain/README.md lists.
      [[ -e /usr/lib/x86_64-linux-gnu/libnss3.so ]] || MISSING+=("<Chrome's libraries, .refchain/README.md>")
      ;;
  esac
  if [[ ${#MISSING[@]} -gt 0 ]]; then
    die "the runner lacks what only root installs: sudo apt-get install -y ${MISSING[*]}"
  fi
  if [[ "$KIND" == wgpu-lavapipe || "$KIND" == goldens-wgpu ]]; then
    mesa_26
  fi
}

# lavapipe from Mesa 26 on. Mesa 25.0.7 (Debian trixie's) returns the wrong
# texel for an anisotropic sampler read with no derivatives, and the contract
# suite's "a sampler asking for more anisotropy than there is is accepted"
# fails there, the right texel on 26.2.8 and on Metal (2026-12-09,
# tool/wgpu_vulkan_docker.sh); the lavapipe budgets in
# flutter3d_app/test/wgpu_parity_test.dart were measured on 26.2.8 too. An
# older Mesa is the runner's to upgrade, said before anything is built rather
# than as one red check an hour in.
mesa_26() {
  local version
  # shellcheck disable=SC2016 # dpkg's field, not the shell's
  version="$(dpkg-query -W -f='${Version}' mesa-vulkan-drivers 2>/dev/null || true)"
  [[ -n "$version" ]] || die "$KIND needs Mesa 26 or later, and dpkg knows no mesa-vulkan-drivers to read its version from"
  version="${version#*:}"
  local major="${version%%.*}"
  if ! [[ "$major" =~ ^[0-9]+$ ]] || ((major < 26)); then
    die "$KIND needs Mesa 26 or later for lavapipe, and this runner has mesa-vulkan-drivers $version: before 26 an anisotropic sampler read with no derivatives returns the wrong texel and the contract suite's anisotropy check fails (.refchain/README.md, Linux runner)"
  fi
  echo "Mesa $version (lavapipe)"
}

# Chrome for Testing, through a wrapper with the two flags a sandboxed runner
# needs: Chrome's own sandbox wants namespaces the runner's bwrap has already
# taken, and /dev/shm in the sandbox is small. The job is sandboxed by the
# runner either way.
CHROME_VERSION=155.0.8059.84
chrome() {
  local dir="$STATE/tools/chrome-$CHROME_VERSION"
  unpacked "chrome-$CHROME_VERSION" \
    "https://storage.googleapis.com/chrome-for-testing-public/$CHROME_VERSION/linux64/chrome-linux64.zip" \
    cf0f049892dea22e6a6db26d47ed0d7776b7158edcbec4634086633df8bafcbc
  # shellcheck disable=SC2016 # "$@" is the wrapper's, not this script's
  printf '#!/bin/sh\nexec "%s" --no-sandbox --disable-dev-shm-usage "$@"\n' \
    "$dir/chrome-linux64/chrome" >"$dir/chrome-ci"
  chmod +x "$dir/chrome-ci"
  # `flutter test --platform chrome`, `dart test -p chrome` and golden_web.py
  # read the first, tool/chrome_sab.sh the second.
  export CHROME_EXECUTABLE="$dir/chrome-ci" F3D_CHROME="$dir/chrome-ci"
}

# `xvfb-run`, ahead of Debian's on the PATH. That one starts Xvfb, then waits
# for the SIGUSR1 that says the server is up; a signal that arrives before
# the shell reaches its `wait` is handled and gone, and the job then waits for
# Xvfb to exit, which it never does. Seen here: a golden run sat for an hour
# and a half with Xvfb up and nothing drawn. This one asks Xvfb for its
# display number on a pipe instead, which cannot be missed. It takes the two
# options the scripts pass, `-a` (any display, which -displayfd always picks)
# and `-s ARGS`.
xvfb() {
  local bin="$STATE/tools/bin"
  mkdir -p "$bin"
  cat >"$bin/xvfb-run" <<'XVFB'
#!/usr/bin/env bash
# Written by tool/refchain_ci.sh, which says why.
set -uo pipefail
server_args=(-screen 0 1280x1024x24)
while [[ $# -gt 0 && "$1" == -* ]]; do
  case "$1" in
    -s | --server-args) read -ra server_args <<<"$2"; shift 2 ;;
    --) shift; break ;;
    *) shift ;;
  esac
done
dir="$(mktemp -d /tmp/xvfb.XXXXXX)"
mkfifo "$dir/display"
Xvfb -displayfd 3 -nolisten tcp "${server_args[@]}" 3>"$dir/display" 2>"$dir/log" &
server=$!
if ! read -r display <"$dir/display"; then
  cat "$dir/log" >&2
  echo "xvfb-run: Xvfb did not start" >&2
  exit 1
fi
DISPLAY=":$display" "$@"
status=$?
kill "$server" 2>/dev/null
wait "$server" 2>/dev/null
rm -rf "$dir"
exit $status
XVFB
  chmod +x "$bin/xvfb-run"
  export PATH="$bin:$PATH"
}

# The shader compilers and the validator tool/ci.sh fails without, rather
# than skips: glslang and naga write the WebGPU tables, DXC lints the HLSL,
# gltf_validator checks an export.
shader_tools() {
  unpacked glslang-16.5.0 \
    https://github.com/KhronosGroup/glslang/releases/download/16.5.0/glslang-16.5.0-linux-x86_64-release.tar.gz \
    b9b1f96acb898a62251b171f7695efcecfc206a530299054071919b06820f657
  unpacked gltf_validator-2.0.0-dev.3.10 \
    https://github.com/KhronosGroup/glTF-Validator/releases/download/2.0.0-dev.3.10/gltf_validator-2.0.0-dev.3.10-linux64.tar.xz \
    168eba887964125abe17ae97899b38d0b3cfd73c266c78424c194929ddcbc522
  unpacked dxc-1.9.2607 \
    https://github.com/microsoft/DirectXShaderCompiler/releases/download/v1.9.2607/linux_dxc_2026_07_29.x86_x64.tar.gz \
    55665c87824051ed4774ff3280a79ccbbb7d39243b9736ca5e98222134112d54
  local dxc="$STATE/tools/dxc-1.9.2607/linux_dxc_2026_07_29.x86_x64"
  # naga publishes no binaries: built once with the runner's cargo, whose
  # CARGO_HOME the runner leaves writable too.
  local naga="$STATE/tools/naga-30.0.1"
  if [[ ! -x "$naga/bin/naga" ]]; then
    command -v cargo >/dev/null || die "naga is built with cargo, and this runner has none on its PATH"
    rm -rf "$naga.partial"
    cargo install naga-cli --version 30.0.1 --locked --root "$naga.partial"
    mv "$naga.partial" "$naga"
  fi
  export PATH="$STATE/tools/glslang-16.5.0/bin:$STATE/tools/gltf_validator-2.0.0-dev.3.10:$dxc/bin:$naga/bin:$PATH"
  export LD_LIBRARY_PATH="$dxc/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
}

# dart_apitool, which the publish check's last step (tool/api_against_pub.sh)
# compares every package's API with pub.dev's through, and fails without. A
# pub package rather than a download: activated once, at the version pinned
# here, into the job's own PUB_CACHE, whose bin/ is where that script looks.
# pub holds each archive to the hash pub.dev publishes for it.
APITOOL_VERSION=0.23.2
apitool() {
  if ! dart pub global list 2>/dev/null | grep -qx "dart_apitool $APITOOL_VERSION"; then
    dart pub global activate dart_apitool "$APITOOL_VERSION" >/dev/null
  fi
  [[ -x "$PUB_CACHE/bin/dart-apitool" ]] || die "dart_apitool $APITOOL_VERSION was activated and $PUB_CACHE/bin/dart-apitool is not there"
}

# Visual Studio's compiler environment, for the suites that call `cl` by name.
# vcvars64.bat is run by cmd from a file rather than from a quoted command
# line, which Git bash would rewrite on the way through.
msvc() {
  local vswhere="/c/Program Files (x86)/Microsoft Visual Studio/Installer/vswhere.exe" vs bat name value
  [[ -x "$vswhere" ]] || die "no Visual Studio; .refchain/README.md lists what the Windows runner needs"
  vs="$("$vswhere" -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath | tr -d '\r')"
  [[ -n "$vs" ]] || die "Visual Studio has no C++ tools (Microsoft.VisualStudio.Component.VC.Tools.x86.x64)"
  bat="$TMPDIR/vcvars.bat"
  printf '@call "%s\\VC\\Auxiliary\\Build\\vcvars64.bat" >nul\r\n@set\r\n' "$vs" >"$bat"
  while IFS='=' read -r name value; do
    value="${value%$'\r'}"
    [[ "$name" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] || continue
    case "$name" in
      Path | PATH) PATH="$(cygpath -p "$value")" ;;
      INCLUDE | LIB | LIBPATH | VCINSTALLDIR | VCToolsInstallDir | VCToolsVersion | VSINSTALLDIR | \
        WindowsSdkDir | WindowsSDKVersion | WindowsSdkBinPath | UniversalCRTSdkDir | UCRTVersion)
        export "${name}=${value}" ;;
    esac
  done < <(cmd.exe //d //c "$(cygpath -w "$bat")")
  export PATH
  command -v cl >/dev/null || die "vcvars64.bat ran and cl is still not on the PATH"
  (cl 2>&1 || true) | head -n 1
}

if [[ "$HOST" == linux ]]; then
  linux_packages
fi

VERSION="${FLUTTER_VERSION:-$(sed -n 's/^flutter = "\(.*\)"$/\1/p' .mise.toml)}"
[[ -n "$VERSION" ]] || die ".mise.toml pins no flutter version"
SDK="$STATE/flutter-$VERSION"
if [[ ! -x "$SDK/bin/flutter" ]]; then
  rm -rf "$SDK.partial"
  git -c core.autocrlf=false -c core.longpaths=true clone --quiet --depth 1 \
    --branch "$VERSION" https://github.com/flutter/flutter.git "$SDK.partial"
  mv "$SDK.partial" "$SDK"
fi

# Named as well as on PATH: a shallow clone has no tags, so `flutter
# --version --machine` reports no flutterRoot, and the scripts that find the
# SDK through it (the example's build_shaders.sh) fall back to this.
export FLUTTER_ROOT="$SDK"
export HOME="$STATE/home"
export PUB_CACHE="$STATE/pub-cache"
export TMPDIR="$STATE/tmp"
export XDG_CONFIG_HOME="$STATE/config"
export GRADLE_USER_HOME="$STATE/gradle"
export PATH="$SDK/bin:$SDK/bin/cache/dart-sdk/bin:$PATH"
mkdir -p "$HOME" "$PUB_CACHE" "$TMPDIR" "$XDG_CONFIG_HOME"
flutter config --no-analytics >/dev/null
dart --disable-analytics >/dev/null
flutter --version

# The workspace resolved and the engine's shader bundle built: what every
# kind below that is not tool/ci.sh needs first.
workspace() {
  flutter pub get
  (cd packages/flutter3d_impeller && dart run bin/build_shader_bundle.dart)
}

# Each argument run as a command in turn, and the job failed at the end if
# any of them did, so one red build does not hide the next.
STATUS=0
each() {
  local cmd
  for cmd in "$@"; do
    echo ""
    echo "── $cmd"
    bash -c "$cmd" || { echo "failed: $cmd"; STATUS=1; }
  done
}

DESKTOP_APPS=(flutter3d_demo_dungeon flutter3d_demo_platformer flutter3d_demo_racing
  flutter3d_demo_arcade flutter3d_demo_strategy flutter3d_editor)
MOBILE_DEMOS=(dungeon platformer racing strategy)

case "$KIND" in
  fast)
    # The shader tools because the sample plugin's bundle step fails without
    # a WebGPU section, which glslang and naga write.
    shader_tools
    exec tool/ci.sh --fast
    ;;
  floor)
    # `fast` on FLUTTER_VERSION from the job's env, with the members whose
    # own floor is above it out of the workspace (`flutter3d_impeller` and
    # its dependents, while one has a floor of its own), and the checkout put back after, since a
    # runner's checkout outlives the job.
    shader_tools
    tool/floor_workspace.sh || exit 1
    tool/ci.sh --fast
    floor_status=$?
    tool/floor_workspace.sh --restore
    exit "$floor_status"
    ;;
  full)
    # In parts on the runner: the whole is more than its six hours. Each
    # part gets the same tools; they are cached, and a part that does not
    # use one pays a checksum for it.
    shader_tools
    chrome
    xvfb
    case ",${ARG:-checks}," in
      *,checks,*) apitool ;;
    esac
    exec tool/ci.sh --no-benchmarks ${ARG:+--part "$ARG"}
    ;;
  benchmarks)
    # The `benchmark` tag, wall-clock thresholds among it, in a job of its
    # own: the runner takes one job at a time, so nothing else is on the
    # machine while these measure. tool/ci.sh's own steps, with the ones
    # that build what they read.
    shader_tools
    exec tool/ci.sh --only '^(pub get|pub get cloud/server|shaders|example shaders|plugin example shaders|effects materials|benchmark frame allocations \(cpu\)|benchmarks)$'
    ;;
  flat-dart)
    # The plain packages resolved and run by Dart alone. The Dart is the one
    # the SDK carries, and without FLUTTER_ROOT pub has no Flutter to find: a
    # pubspec that names it fails here the way it would for a caller.
    exec env -u FLUTTER_ROOT PATH="$SDK/bin/cache/dart-sdk/bin:/usr/bin:/bin" tool/flat_dart_check.sh
    ;;
  goldens-cpu)
    workspace
    (cd packages/flutter3d/example && ./tool/build_shaders.sh)
    xvfb
    exec xvfb-run -a packages/flutter3d/tool/golden.sh --cpu ${SCENES[@]+"${SCENES[@]}"}
    ;;
  goldens-wgpu)
    # The fifth set on Linux: the same scenes through wgpu-native on Mesa's
    # software Vulkan, asked for by name so that a missing ICD is a failure
    # rather than another adapter's picture. Recorded into a directory of
    # its own and compared scene by scene with the set a Mac's GPU recorded
    # through the same WGSL and with Impeller's, at the parity line
    # (flutter3d_app/test/wgpu_parity_test.dart): lavapipe is another
    # rasteriser, and on 2026-12-09 drew half the scenes a few pixels off
    # Metal's, so held to zero against that set it would fail most of them
    # for nothing. tool/wgpu_vulkan_docker.sh runs the same on a Mac.
    # glslang and naga for the example's WGSL section, which `loaded-shader`
    # draws from on wgpu.
    shader_tools
    workspace
    (cd packages/flutter3d/example && ./tool/build_shaders.sh)
    xvfb
    frames="$PWD/build/wgpu-frames/vulkan"
    rm -rf "$frames"
    F3D_WGPU_BACKEND=vulkan F3D_WGPU_FALLBACK=1 xvfb-run -a \
      packages/flutter3d/tool/golden.sh --wgpu "--out=$frames" ${SCENES[@]+"${SCENES[@]}"} || STATUS=1
    # Three scenes have lavapipe's own budget there, named by the adapter.
    (cd packages/flutter3d_app && F3D_WGPU_FRAMES="$frames" F3D_WGPU_ADAPTER=lavapipe \
      flutter test test/wgpu_parity_test.dart) || STATUS=1
    exit $STATUS
    ;;
  goldens-app)
    [[ -n "$ARG" && -d "apps/$ARG" ]] || die "goldens-app needs an application: flutter3d_modeler or flutter3d_showcase"
    workspace
    cd "apps/$ARG"
    # The rest goes to `flutter test`: `--update-goldens`, a test file.
    exec flutter test --tags golden "${@:3}"
    ;;
  goldens-web)
    [[ "$ARG" == webgl || "$ARG" == webgpu ]] || die "goldens-web needs a backend: webgl or webgpu"
    # glslang and naga too: without them the example's bundle has no WGSL
    # and `loaded-shader` has nothing to load on WebGPU.
    shader_tools
    chrome
    # No GPU and no display: ANGLE on SwiftShader rather than the default,
    # which looks for an X server, fails, and takes the GPU process down with
    # it; and WebGPU on the SwiftShader Vulkan that Chrome for Testing ships.
    # Later flags win, so these override the table's `--use-angle=default`.
    FLUTTER3D_WEB_CHROME_FLAGS="--use-angle=swiftshader"
    if [[ "$ARG" == webgpu ]]; then
      FLUTTER3D_WEB_CHROME_FLAGS+=" --enable-unsafe-webgpu --enable-features=Vulkan --use-vulkan=swiftshader --use-webgpu-adapter=swiftshader --disable-vulkan-surface"
    fi
    export FLUTTER3D_WEB_CHROME_FLAGS
    # Ninety frames rasterised on the CPU take longer than on the Mac's GPU
    # the default was measured on.
    export FLUTTER3D_WEB_SCENE_TIMEOUT="${FLUTTER3D_WEB_SCENE_TIMEOUT:-300}"
    workspace
    (cd packages/flutter3d/example && ./tool/build_shaders.sh)
    exec packages/flutter3d_webgl/tool/golden_web.sh "--backend=$ARG" ${SCENES[@]+"${SCENES[@]}"}
    ;;
  builds-web)
    workspace
    exec tool/build_apps.sh --all web
    ;;
  desktop-linux | desktop-windows)
    if [[ "$KIND" == desktop-windows ]]; then
      # `flutter build windows` takes CMake from Visual Studio's own
      # component, not from a CMake installed beside it, and says so only
      # after resolving the workspace.
      vs="$("/c/Program Files (x86)/Microsoft Visual Studio/Installer/vswhere.exe" -latest -products '*' \
        -requires Microsoft.VisualStudio.Component.VC.CMake.Project -property installationPath | tr -d '\r')"
      [[ -n "$vs" ]] || die "Visual Studio lacks Microsoft.VisualStudio.Component.VC.CMake.Project; .refchain/README.md has the command"
    fi
    workspace
    target="${KIND#desktop-}"
    builds=()
    for app in "${DESKTOP_APPS[@]}"; do
      builds+=("cd apps/$app && flutter build $target --debug")
    done
    each "${builds[@]}"
    exit $STATUS
    ;;
  android)
    # A JDK and the Android SDK's command-line tools, pinned; the platforms,
    # build tools and NDK the Gradle plugin asks for, it installs itself into
    # the same writable SDK once the licences are accepted.
    unpacked jdk-21.0.12.1 \
      "https://github.com/adoptium/temurin21-binaries/releases/download/jdk-21.0.12.1%2B1/OpenJDK21U-jdk_x64_linux_hotspot_21.0.12.1_1.tar.gz" \
      ce79869e1307ed8ee1e2baa86a412b1eb5b75d10a01006d788a6f968bcfaee94
    export JAVA_HOME="$STATE/tools/jdk-21.0.12.1/jdk-21.0.12.1+1"
    export ANDROID_HOME="$STATE/android-sdk"
    # The Gradle plugin keeps its own settings under the JVM's user.home,
    # which is the account's home and not $HOME, unless told otherwise.
    export ANDROID_USER_HOME="$STATE/android-user"
    # The applications ask Gradle for an 8 GB heap, and the Linux runner has
    # 7 GB in all. The Gradle home's properties win over a project's, so the
    # runner's limit is set there and the applications' files stay as they are.
    mkdir -p "$GRADLE_USER_HOME"
    printf '%s\n' 'org.gradle.jvmargs=-Xmx3g -XX:MaxMetaspaceSize=1g' \
      'kotlin.daemon.jvmargs=-Xmx1g' 'org.gradle.workers.max=2' >"$GRADLE_USER_HOME/gradle.properties"
    if [[ ! -x "$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager" ]]; then
      unpacked cmdline-tools-16111833 \
        https://dl.google.com/android/repository/commandlinetools-linux-16111833_latest.zip \
        0877a1d048fe4a24efe2eff536ca4223f7adeb58648bb81909d33c446918cfa8
      mkdir -p "$ANDROID_HOME/cmdline-tools"
      cp -R "$STATE/tools/cmdline-tools-16111833/cmdline-tools" "$ANDROID_HOME/cmdline-tools/latest"
    fi
    export PATH="$JAVA_HOME/bin:$ANDROID_HOME/cmdline-tools/latest/bin:$PATH"
    yes | sdkmanager --licenses >/dev/null || true
    sdkmanager --install platform-tools >/dev/null
    workspace
    builds=()
    for demo in "${MOBILE_DEMOS[@]}"; do
      builds+=("cd apps/flutter3d_demo_$demo && flutter build apk --debug")
    done
    each "${builds[@]}"
    exit $STATUS
    ;;
  godot)
    unpacked godot-4.3 \
      https://github.com/godotengine/godot/releases/download/4.3-stable/Godot_v4.3-stable_linux.x86_64.zip \
      7de56444b130b10af84d19c7e0cf63cf9e9937ee4ba94364c3b7dd114253ca21
    godot="$STATE/tools/godot-4.3/Godot_v4.3-stable_linux.x86_64"
    "$godot" --headless --version
    flutter pub get
    exec dart run godot_check:godot_check --godot="$godot"
    ;;
  tapes)
    if [[ "$HOST" == windows ]]; then
      msvc
      column="MSVC/x64"
    else
      clang --version | head -n 1
      column="clang/x64 Linux"
    fi
    # The shader bundle too: the versioned tapes play through applications
    # that load it.
    workspace
    out=packages/flutter3d_physics_native/build/tape_parity
    (cd packages/flutter3d_physics_native && tool/digest_platforms.sh tapes vm) || STATUS=1
    tool/tape_parity_column.sh "$out/vm.txt" "$column" >"$out/column.md" || STATUS=1
    cat "$out/column.md"
    # The tapes recorded under simulation versions of their own, through
    # their games, held to their own table.
    (cd packages/flutter3d_physics_native && tool/digest_platforms.sh versioned vm) || STATUS=1
    tool/tape_parity_column.sh "$out/versioned-vm.txt" "$column" \
      doc/parity/versioned-tapes.md >"$out/column-versioned.md" || STATUS=1
    cat "$out/column-versioned.md"
    exit $STATUS
    ;;
  hook-matrix)
    # Every line of the physics hook's target table this runner has a
    # compiler for: Linux its own, Windows MSVC's, the Mac Apple's and the
    # NDK's. A line it cannot try is listed as skipped; one that fails to
    # build fails the job.
    if [[ "$HOST" == windows ]]; then
      msvc
    fi
    flutter pub get
    cd packages/flutter3d_physics_native
    exec dart run tool/hook_matrix.dart
    ;;
  windows-angle)
    # The conformance checks through Impeller's OpenGL ES backend on ANGLE,
    # which the Windows embedder draws through; on this runner Direct3D
    # picks WARP, the software adapter.
    msvc
    workspace
    (cd packages/flutter3d/example && ./tool/build_shaders.sh)
    mkdir -p build/conformance
    FLUTTER3D_CONFORMANCE_LOG="$PWD/build/conformance/windows-angle.log" \
      exec packages/flutter3d_impeller/tool/conformance.sh --windows
    ;;
  windows-native)
    msvc
    flutter pub get
    each "cd packages/flutter3d_physics_native && flutter test" \
      "cd packages/flutter3d_wgpu && F3D_WGPU_BACKEND=dx12 F3D_WGPU_FALLBACK=1 flutter test test/sidecar_test.dart test/drawing_device_test.dart" \
      "cd packages/flutter3d_app && F3D_WGPU_BACKEND=dx12 F3D_WGPU_FALLBACK=1 flutter test test/wgpu_drawing_conformance_test.dart"
    exit $STATUS
    ;;
  goldens-wgpu-dx12)
    # The wgpu set on Direct3D 12 through WARP, recorded into a directory of
    # its own and compared scene by scene with the set a Mac recorded on Metal
    # and with Impeller's (flutter3d_app/test/wgpu_parity_test.dart): WARP is
    # another rasteriser, so the answer is a distance per scene, not zero.
    # Without glslang and naga on the PATH the example's bundle has no WGSL
    # section, and `loaded-shader` is then the one scene expected to fail.
    msvc
    workspace
    (cd packages/flutter3d/example && ./tool/build_shaders.sh)
    frames="$PWD/build/wgpu-frames/dx12"
    rm -rf "$frames"
    F3D_WGPU_BACKEND=dx12 F3D_WGPU_FALLBACK=1 packages/flutter3d/tool/golden.sh \
      --wgpu "--out=$frames" ${SCENES[@]+"${SCENES[@]}"} || STATUS=1
    (cd packages/flutter3d_app && F3D_WGPU_FRAMES="$frames" flutter test test/wgpu_parity_test.dart) || STATUS=1
    exit $STATUS
    ;;
  wgpu-lavapipe)
    # The Linux tier: the drawing device through the whole contract suite on
    # Mesa's software Vulkan, asked for by name so that no adapter is a
    # failure rather than a run of declined checks, then the engine's frame
    # drawn and presented by copy.
    flutter pub get
    each "cd packages/flutter3d_wgpu && F3D_WGPU_BACKEND=vulkan F3D_WGPU_FALLBACK=1 flutter test test/sidecar_test.dart test/drawing_device_test.dart" \
      "cd packages/flutter3d_app && F3D_WGPU_BACKEND=vulkan F3D_WGPU_FALLBACK=1 flutter test test/wgpu_drawing_conformance_test.dart test/wgpu_drawing_test.dart"
    exit $STATUS
    ;;
  wgpu-multiview)
    # The `multiview` user define is read from the workspace's root pubspec
    # alone, so this checkout's gets it; nothing is committed. The hook
    # falls back to the release where cargo cannot build, and the test then
    # skips, which this job counts as a failure: it exists to build it.
    printf '\nhooks:\n  user_defines:\n    flutter3d_wgpu:\n      multiview: true\n' >> pubspec.yaml
    flutter pub get
    out="$(cd packages/flutter3d_app && flutter test test/wgpu_multiview_test.dart 2>&1)" || STATUS=1
    printf '%s\n' "$out"
    if grep -q 'links the released wgpu-native' <<<"$out"; then
      echo "the multiview build of wgpu-native was not linked" >&2
      STATUS=1
    fi
    exit $STATUS
    ;;
  gpu)
    workspace
    (cd packages/flutter3d/example && ./tool/build_shaders.sh)
    packages/flutter3d/tool/golden.sh || STATUS=1
    # The wgpu set on the GPU it was recorded on, Metal through wgpu-native.
    packages/flutter3d/tool/golden.sh --wgpu || STATUS=1
    packages/flutter3d_impeller/tool/conformance.sh || STATUS=1
    (cd packages/flutter3d_plugin_runtime/example/gpu && tool/render_conformance.sh) || STATUS=1
    exit $STATUS
    ;;
  ios)
    workspace
    builds=()
    for demo in "${MOBILE_DEMOS[@]}"; do
      builds+=("cd apps/flutter3d_demo_$demo && flutter build ios --no-codesign")
    done
    each "${builds[@]}"
    exit $STATUS
    ;;
  pacing)
    workspace
    exec tool/pacing.sh --label macos-ci
    ;;
  android-emulator)
    # A JDK and the Android SDK's command-line tools for the Mac, pinned;
    # the emulator, the platform tools and an arm64 system image installed
    # through them, which holds each package to the repository's own sums.
    # The emulator boots headless under Hypervisor.framework, which the
    # runner's LaunchAgent session has.
    unpacked jdk-21.0.12.1-mac \
      "https://github.com/adoptium/temurin21-binaries/releases/download/jdk-21.0.12.1%2B1/OpenJDK21U-jdk_aarch64_mac_hotspot_21.0.12.1_1.tar.gz" \
      3623232f33a9c3baadf304480b2535f9a3cba8a58d42ecbb438ba267315d9998
    export JAVA_HOME="$STATE/tools/jdk-21.0.12.1-mac/jdk-21.0.12.1+1/Contents/Home"
    export ANDROID_HOME="$STATE/android-sdk"
    export ANDROID_USER_HOME="$STATE/android-user"
    export ANDROID_AVD_HOME="$STATE/android-avd"
    mkdir -p "$ANDROID_AVD_HOME"
    if [[ ! -x "$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager" ]]; then
      unpacked cmdline-tools-mac-15641748 \
        https://dl.google.com/android/repository/commandlinetools-mac-15641748_latest.zip \
        a2253766e128f6d4ff594d23857b67f52028a7e8773b2634dcc3d3e60d13b290
      mkdir -p "$ANDROID_HOME/cmdline-tools"
      cp -R "$STATE/tools/cmdline-tools-mac-15641748/cmdline-tools" "$ANDROID_HOME/cmdline-tools/latest"
    fi
    export PATH="$JAVA_HOME/bin:$ANDROID_HOME/cmdline-tools/latest/bin:$PATH"
    image='system-images;android-35;google_apis;arm64-v8a'
    yes | sdkmanager --licenses >/dev/null || true
    sdkmanager --install platform-tools emulator "$image" >/dev/null
    workspace
    (cd packages/flutter3d/example && ./tool/build_shaders.sh)
    mkdir -p build/conformance
    for mode in gles vulkan; do
      FLUTTER3D_AVD_IMAGE="$image" \
        FLUTTER3D_CONFORMANCE_LOG="$PWD/build/conformance/android-$mode.log" \
        packages/flutter3d_impeller/tool/android_emulator_conformance.sh "$mode" \
        --report "$PWD/build/conformance/android-emulator.tsv" || STATUS=1
    done
    exit $STATUS
    ;;
  *) die "unknown kind: $KIND (the kinds are in the header of tool/refchain_ci.sh)" ;;
esac
