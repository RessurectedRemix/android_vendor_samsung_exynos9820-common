#!/usr/bin/env bash
# Rebuild native tools from the same patched Mesa tree. No downloads or sudo.
set -euo pipefail
: "${TOP:?}" "${MESA:?}" "${DRM:?}" "${HOST_TOOLS:?}"
cd "$TOP"
export PATH="$HOST_TOOLS/python-env/bin:$PATH"
# Reuse the host (not Android) dependencies already used by the old native build.
# An explicit NATIVE_PKG_CONFIG_PATH or NATIVE_LLVM_CONFIG can disambiguate.
old="$HOST_TOOLS/native-mesa-build"
if [[ -z ${NATIVE_PKG_CONFIG_PATH:-} && -f "$old/meson-info/intro-buildoptions.json" ]]; then
    NATIVE_PKG_CONFIG_PATH=$(python3 - "$old/meson-info/intro-buildoptions.json" <<'PY'
import json,sys
opts={x['name']:x['value'] for x in json.load(open(sys.argv[1]))}
v=opts.get('pkg_config_path',[])
print(':'.join(v) if isinstance(v,list) else v)
PY
)
fi
# Old dependency paths may also have been inherited through the environment.
if [[ -z ${NATIVE_PKG_CONFIG_PATH:-} && -f "$old/meson-logs/meson-log.txt" ]]; then
    NATIVE_PKG_CONFIG_PATH=$(python3 - "$old/meson-logs/meson-log.txt" <<'PY2'
import sys,re,os
for line in open(sys.argv[1],errors='replace'):
    m=re.match(r'\s*env\[PKG_CONFIG_PATH\]\s*:\s*(.*)',line)
    if m:
        dirs=[p for p in m[1].strip().strip("'\"").split(':') if os.path.isdir(p)]
        if dirs: print(':'.join(dirs)); break
PY2
)
fi
export PKG_CONFIG_PATH="$TOP/native-drm-prefix/lib/pkgconfig${NATIVE_PKG_CONFIG_PATH:+:$NATIVE_PKG_CONFIG_PATH}${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}"
unset PKG_CONFIG_LIBDIR PKG_CONFIG_SYSROOT_DIR
# Prefer the exact previous LLVM discovery, when its binary is still available.
if [[ -z ${NATIVE_LLVM_CONFIG:-} && -f "$old/meson-logs/meson-log.txt" ]]; then
    NATIVE_LLVM_CONFIG=$(python3 - "$old/meson-logs/meson-log.txt" <<'PY'
import re,sys,os
for line in open(sys.argv[1],errors='replace'):
    for path in re.findall(r'/[^\s\[\](),\'\"]*/llvm-config(?:-\d+)?',line):
        if os.path.isfile(path) and os.access(path,os.X_OK):
            print(path); sys.exit(0)
PY
)
fi
if [[ -z ${NATIVE_LLVM_CONFIG:-} ]]; then
    NATIVE_LLVM_CONFIG=$(command -v llvm-config-21 || command -v llvm-config || true)
fi
[[ -x "$NATIVE_LLVM_CONFIG" ]] || { echo 'STOP: native LLVM not found; set NATIVE_LLVM_CONFIG to existing host llvm-config'; exit 1; }
[[ "$($NATIVE_LLVM_CONFIG --version)" == 21.* ]] || { echo 'STOP: expected the existing native LLVM 21 toolchain'; exit 1; }
export PATH="$(dirname "$NATIVE_LLVM_CONFIG"):$PATH"
# LLVM's native binaries must not be replaced by an Android compiler.
for dep in LLVMSPIRVLib SPIRV-Tools; do
    pkg-config --exists "$dep" || { echo "STOP: missing native $dep; set NATIVE_PKG_CONFIG_PATH to the existing host dependency pkgconfig directories"; exit 1; }
    echo "HOST_DEP: $dep $(pkg-config --modversion "$dep") $(pkg-config --variable=pcfiledir "$dep")"
done
printf '[binaries]\nllvm-config = %s\n' "'${NATIVE_LLVM_CONFIG}'" > native.ini
# Static libdrm is built from the same supplied 2.4.134 archive for host tools.
meson setup native-drm "$DRM" --prefix "$TOP/native-drm-prefix" --libdir lib \
    --wrap-mode=nodownload -Ddefault_library=static -Dintel=disabled -Dradeon=disabled \
    -Damdgpu=disabled -Dnouveau=disabled -Dvmwgfx=disabled -Dvc4=disabled \
    -Detnaviv=disabled -Dexynos=disabled -Domap=disabled -Dtegra=disabled \
    -Dcairo-tests=disabled -Dvalgrind=disabled -Dman-pages=disabled -Dtests=false
ninja -j "${JOBS:-8}" -C native-drm install
meson setup native-mesa "$MESA" --native-file native.ini --prefix "$TOP/native-prefix" --libdir lib \
    --buildtype release --wrap-mode=nodownload -Dplatforms=[] -Dgallium-drivers=panfrost \
    -Dvulkan-drivers=panfrost -Dgallium-rusticl=false -Dpanfrost-rust=false \
    -Dmesa-clc=enabled -Dprecomp-compiler=enabled -Dinstall-mesa-clc=true \
    -Dinstall-precomp-compiler=true -Dllvm=enabled -Dgallium-va=disabled \
    -Degl=disabled -Dgles1=disabled -Dgles2=disabled -Dopengl=false \
    -Dglx=disabled -Dgbm=disabled -Dallow-fallback-for=[] -Dxmlconfig=disabled \
    -Dexpat=disabled -Dzstd=disabled -Dvalgrind=disabled -Dlibunwind=disabled \
    -Dlmsensors=disabled -Dbuild-tests=false -Dperfetto=false -Dvulkan-layers=[] \
    -Dtools=[] -Dvideo-codecs=[]
# Build only the three native generators, not a desktop graphics stack.
ninja -j "${JOBS:-8}" -C native-mesa src/compiler/clc/mesa_clc src/compiler/spirv/vtn_bindgen2 src/panfrost/clc/panfrost_compile
mkdir -p "$TOP/native-prefix/bin"
for tool in src/compiler/clc/mesa_clc src/compiler/spirv/vtn_bindgen2 src/panfrost/clc/panfrost_compile; do
    install -m 755 "native-mesa/$tool" "$TOP/native-prefix/bin/$(basename "$tool")"
    # ldd verifies native dynamic loader dependencies without running generators.
    deps=$(ldd "$TOP/native-prefix/bin/$(basename "$tool")")
    printf '%s\n' "$deps"
    if grep -q 'not found' <<< "$deps"; then echo "STOP: missing native tool runtime dependency: $tool"; exit 1; fi
done
sha256sum "$TOP/native-prefix/bin/"* > "$TOP/native-tools.sha256"
echo NATIVE_TOOLS_VERIFIED
