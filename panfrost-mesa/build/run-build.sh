#!/usr/bin/env bash
# BUILD ONLY. No writes to ROM checkout or existing vendor binaries.
set -euo pipefail
umask 077
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
cd "$ROOT"
sha256sum --strict -c SHA256SUMS
(cd "$SOURCE_DIR"; sha256sum --strict -c "$ROOT/SOURCE_SHA256SUMS")
export ROM=${ROM:-/serverhive/freerunner4ever/ressurected}
export PRODUCT=${PRODUCT:-beyond2lte}
export HOST_TOOLS=${HOST_TOOLS:-$HOME/panfrost-rusticl-provider-build.qjLdUn/work}
export NDK=${NDK:-$HOME/panfrost-rusticl-deps.I5y7uc/dependencies/ndk/android-ndk-r29}
export LIBCXX=${LIBCXX:-$ROM/prebuilts/clang/host/linux-x86/clang-r596125}
export JOBS=${JOBS:-8}
[[ $JOBS =~ ^[1-9][0-9]*$ && $PRODUCT =~ ^[a-zA-Z0-9_]+$ ]]
export PATH="$HOST_TOOLS/python-env/bin:$PATH"
mkdir -p "$ROM/out"
TOP=$(mktemp -d "$ROM/out/panfrost-mesa27-build.XXXXXXXX")
export TOP
exec > >(tee "$TOP/build.log") 2>&1
trap 'rc=$?; echo "BUILD_STOPPED: exit=$rc workspace=$TOP (vendor not modified)"; exit "$rc"' ERR
printf 'BUILD_WORKSPACE: %s\n' "$TOP"
for tool in python3 git unzip meson ninja cc pkg-config sha256sum; do command -v "$tool"; done
python3 - "$(meson --version)" <<'PY'
import sys,re
v=tuple(map(int,re.match(r'\d+(?:\.\d+)+',sys.argv[1])[0].split('.')))
assert v >= (1,7), 'Mesa 27 requires Meson >=1.7'
PY
TC=$NDK/toolchains/llvm/prebuilt/linux-x86_64/bin
for t in aarch64-linux-android34-clang armv7a-linux-androideabi34-clang llvm-ar llvm-strip llvm-readelf; do test -x "$TC/$t"; done
test -d "$LIBCXX/android_libc++/platform/aarch64/include/c++/v1"
test -d "$LIBCXX/android_libc++/platform/arm/include/c++/v1"
test -d "$ROM/out/target/product/$PRODUCT/vendor/lib64"
test -d "$ROM/out/target/product/$PRODUCT/vendor/lib"
VENDOR=$ROM/vendor/samsung/exynos9820-common/panfrost-mesa
files=(libEGL_mesa.so libGLESv1_CM_mesa.so libGLESv2_mesa.so libgallium_dri.so libvulkan_panfrost.so)
# Retain a byte-for-byte backup of the actual installed inputs, not an older archive.
mkdir -p "$TOP/baseline/lib" "$TOP/baseline/lib64" "$TOP/sources"
for lib in lib lib64; do
    for f in "${files[@]}"; do
        test -f "$VENDOR/$lib/$f" && test ! -L "$VENDOR/$lib/$f"
        cp -p -- "$VENDOR/$lib/$f" "$TOP/baseline/$lib/$f"
    done
done
cp -p "$VENDOR/Android.bp" "$TOP/baseline/Android.bp"
(cd "$TOP/baseline"; sha256sum Android.bp lib/*.so lib64/*.so) > "$TOP/baseline.sha256"
(cd "$VENDOR"; sha256sum -c "$TOP/baseline.sha256")
unzip -q "$SOURCE_DIR/mesa.zip" -d "$TOP/sources"
unzip -q "$SOURCE_DIR/libdrm.zip" -d "$TOP/sources"
export MESA="$TOP/sources/mesa-main" DRM="$TOP/sources/libdrm-main"
test "$(cat "$MESA/VERSION")" = 27.0.0-devel
grep -q "version : '2.4.134'" "$DRM/meson.build"
# Check all patches before any source change, then apply only to isolated copy.
for patch in "$ROOT"/patches/*.patch; do (cd "$MESA"; git apply --check --whitespace=error-all "$patch"); done
for patch in "$ROOT"/patches/*.patch; do (cd "$MESA"; git apply --whitespace=error-all "$patch"); done
(cd "$MESA"; sha256sum -c "$ROOT/patched-source.sha256")
# The host model uses the helper extracted from the actual patched source.
mkdir -p "$TOP/tests"
cp "$ROOT/tests/test-linearize.c" "$TOP/tests/"
python3 - "$MESA" "$TOP/tests/linearize-helper.inc" <<'PY'
import pathlib,sys
s=(pathlib.Path(sys.argv[1])/'src/gallium/drivers/panfrost/pan_resource.c').read_text()
i=s.index('/* Prepare the linear layout'); j=s.index('static void\npanfrost_ptr_unmap',i)
pathlib.Path(sys.argv[2]).write_text(s[i:j])
PY
cmp "$TOP/tests/linearize-helper.inc" "$ROOT/tests/linearize-helper.inc"
cc -std=c11 -Wall -Wextra -Werror "$TOP/tests/test-linearize.c" -o "$TOP/tests/test-linearize"
"$TOP/tests/test-linearize"
bash "$ROOT/build-native.sh"
bash "$ROOT/build-cross.sh"
python3 "$ROOT/verify-binaries.py" --top "$TOP" --readelf "$TC/llvm-readelf" --rom "$ROM" --product "$PRODUCT"
(cd "$VENDOR"; sha256sum -c "$TOP/baseline.sha256")
mkdir -p "$TOP/candidate/lib" "$TOP/candidate/lib64"
for f in "${files[@]}"; do
    cp -p "$TOP/stripped-arm/$f" "$TOP/candidate/lib/$f"
    cp -p "$TOP/stripped-arm64/$f" "$TOP/candidate/lib64/$f"
done
(cd "$TOP/candidate"; sha256sum lib/*.so lib64/*.so > SHA256SUMS; sha256sum -c SHA256SUMS)
echo "BUILD_AND_ELF_CHECKS_PASSED: $TOP/candidate"
echo "BASELINE_BACKUP: $TOP/baseline"
echo "BUILD_LOG: $TOP/build.log"
echo 'VENDOR_UNCHANGED: 10/10 binaries and Android.bp; no install or commit performed'
