#!/bin/bash
# Cross-build Mesa Panfrost (EGL/GLES + Vulkan) for Android, both ABIs.
#
# Non-stub Android build: Mesa links the ROM's own vendor/LLNDK libraries
# and enables its gralloc4 (IMapper 4.0) backend, so it reads fourcc,
# modifier and plane layouts from Exynos gralloc4 metadata (needed for YUV).
# C++ is compiled against the platform libc++ headers of the ROM's vendor
# clang and linked to the ROM's libc++.so, matching the HIDL/libgralloctypes
# ABI. C code, bionic and the driver use the NDK r29 toolchain.
#
# Reuses an existing Android NDK, Python environment and native Mesa host
# tools. Mesa sources are prepared in the output directory for this build.

# A fresh isolated workspace created by run-build.sh. No installation into ROM.
set -euo pipefail
: "${TOP:?isolated build root required}" "${ROM:?ROM path required}" "${MESA:?verified Mesa source required}" "${DRM:?verified libdrm source required}"
PRODUCT=${PRODUCT:-beyond2lte}
HOST_TOOLS=${HOST_TOOLS:-$HOME/panfrost-rusticl-provider-build.qjLdUn/work}
NDK=${NDK:-$HOME/panfrost-rusticl-deps.I5y7uc/dependencies/ndk/android-ndk-r29}
TC=$NDK/toolchains/llvm/prebuilt/linux-x86_64/bin
LIBCXX=${LIBCXX:-$ROM/prebuilts/clang/host/linux-x86/clang-r596125}
OUT=$ROM/out/target/product/$PRODUCT
GEN=$ROM/out/soong/.intermediates
API=34
SDK=34
export PATH="$TOP/native-prefix/bin:$HOST_TOOLS/python-env/bin:$PATH"
unset PKG_CONFIG_PATH PKG_CONFIG_LIBDIR PKG_CONFIG_SYSROOT_DIR
cd "$TOP"

# Write a pkg-config file: name version cflags libs
pc() {
	cat > "$PCDIR/$1.pc" <<EOF
Name: $1
Description: ROM library $1
Version: $2
Cflags: $3
Libs: $4
EOF
}

setup_abi() { # abi triple cpu_family cpu libdir libcxx-arch
	local abi=$1 triple=$2 fam=$3 cpu=$4 lib=$5 cxx=$6
	# Link the LLNDK libraries against the ROM's vendor stubs, as Soong
	# does for vendor modules: references stay unversioned (the stubs have
	# no version script), Soong's ELF check accepts them, and only symbols
	# exported to vendor code can be used.
	local LL=$TOP/llndk-$abi
	test ! -e "$LL"
	mkdir -p "$LL"
	local m
	for m in system/logging/liblog/liblog frameworks/native/libs/nativewindow/libnativewindow system/core/libsync/libsync; do
		local stub
		stub=$(ls "$GEN/$m"/android_vendor_${abi}_*_shared/$(basename "$m").so 2>/dev/null | sed -n '1p')
		[ -n "$stub" ] || { echo "ERROR: no vendor stub for $m ($abi); build the ROM once first"; exit 1; }
		ln -s "$stub" "$LL/"
	done
	local L="-L$LL -L$OUT/vendor/$lib -L$OUT/system/$lib"
	PCDIR=$TOP/pc-$abi
	test ! -e "$PCDIR"
	mkdir -p "$PCDIR"
	local I="-I$ROM"
	pc cutils 0 "$I/system/core/libcutils/include $I/system/core/libutils/include $I/system/core/libsystem/include $I/system/logging/liblog/include" "$L -lcutils"
	pc hardware 0 "$I/hardware/libhardware/include $I/system/core/libsystem/include $I/system/core/libcutils/include" "$L -lhardware"
	pc log 0 "$I/system/logging/liblog/include" "$L -llog"
	pc android-hwvulkan-headers 0 "$I/frameworks/native/vulkan/include $I/system/core/libsystem/include" ""
	pc sync 0 "$I/system/core/libsync/include" "$L -lsync"
	pc nativewindow 0 "$I/frameworks/native/libs/nativewindow/include $I/frameworks/native/libs/nativebase/include $I/frameworks/native/libs/arect/include $I/system/core/libsystem/include" "$L -lnativewindow"
	local G="$GEN/hardware/interfaces/graphics"
	local H="$GEN/system/libhidl/transport"
	local mapper_cflags=(
		"$I/system/core/libutils/include $I/system/core/libutils/binder/include $I/system/libbase/include"
		"$I/external/fmtlib/include $I/system/libhidl/base/include $I/system/libhidl/transport/include"
		"$I/system/libfmq/base $I/system/libhwbinder/include"
		"-I$H/manager/1.0/android.hidl.manager@1.0_genc++_headers/gen"
		"-I$H/manager/1.1/android.hidl.manager@1.1_genc++_headers/gen"
		"-I$H/manager/1.2/android.hidl.manager@1.2_genc++_headers/gen"
		"-I$H/base/1.0/android.hidl.base@1.0_genc++_headers/gen"
		"$I/frameworks/native/libs/gralloc/types/include"
		"-I$G/common/1.0/android.hardware.graphics.common@1.0_genc++_headers/gen"
		"-I$G/common/1.1/android.hardware.graphics.common@1.1_genc++_headers/gen"
		"-I$G/common/1.2/android.hardware.graphics.common@1.2_genc++_headers/gen"
		"-I$G/mapper/4.0/android.hardware.graphics.mapper@4.0_genc++_headers/gen"
		"$I/frameworks/native/libs/binder/ndk/include_cpp $I/frameworks/native/libs/binder/ndk/include_ndk"
		"$I/frameworks/native/libs/binder/ndk/include_platform"
		"-I$GEN/hardware/interfaces/common/aidl/android.hardware.common-V2-ndk-source/gen/include"
		"-I$G/common/aidl/android.hardware.graphics.common-V7-ndk-source/gen/include"
		"$I/system/core/libsystem/include"
	)
	pc android.hardware.graphics.mapper 4.0 "${mapper_cflags[*]}" \
		"$L -landroid.hardware.graphics.mapper@4.0 -lgralloctypes -lhidlbase -lutils -lbase -lbinder_ndk"
	cp "$TOP/prefix-$abi/lib/pkgconfig/libdrm.pc" "$PCDIR/"

	local X=$LIBCXX/android_libc++/platform/$cxx/include/c++/v1
	cat > "cross-$abi.ini" <<EOF
[binaries]
c = '$TC/$triple$API-clang'
cpp = '$TC/$triple$API-clang++'
ar = '$TC/llvm-ar'
strip = '$TC/llvm-strip'
pkg-config = '/usr/bin/pkg-config'

[properties]
needs_exe_wrapper = true
pkg_config_libdir = ['$PCDIR']

[built-in options]
cpp_args = ['-nostdinc++', '-isystem', '$X', '-isystem', '$LIBCXX/include/c++/v1']
c_link_args = ['-L$LL', '-Wl,--allow-shlib-undefined', '-Wl,-rpath-link,$OUT/vendor/$lib', '-Wl,-rpath-link,$OUT/system/$lib']
cpp_link_args = ['-nostdlib++', '-L$LL', '-L$OUT/vendor/$lib', '-lc++', '-Wl,--allow-shlib-undefined', '-Wl,-rpath-link,$OUT/vendor/$lib', '-Wl,-rpath-link,$OUT/system/$lib']

[host_machine]
system = 'android'
cpu_family = '$fam'
cpu = '$cpu'
endian = 'little'
EOF
}

build_drm() {
	local abi=$1
	echo "=== libdrm $abi"
	test ! -e "drm-$abi" && test ! -e "prefix-$abi"
	mkdir -p "$TOP/drm-pc-empty-$abi"
	cat > "cross-drm-$abi.ini" <<EOF
[binaries]
c = '$TC/$2$API-clang'
ar = '$TC/llvm-ar'
strip = '$TC/llvm-strip'
pkg-config = '/usr/bin/pkg-config'
[properties]
needs_exe_wrapper = true
pkg_config_libdir = ['${TOP}/drm-pc-empty-$abi']
[host_machine]
system = 'android'
cpu_family = '$3'
cpu = '$4'
endian = 'little'
EOF
	meson setup "drm-$abi" "$DRM" --cross-file "cross-drm-$abi.ini" \
		--prefix "$TOP/prefix-$abi" --libdir lib -Ddefault_library=static --wrap-mode=nodownload \
		-Dintel=disabled -Dradeon=disabled -Damdgpu=disabled \
		-Dnouveau=disabled -Dvmwgfx=disabled \
		-Dvc4=disabled -Detnaviv=disabled -Dexynos=disabled \
		-Domap=disabled -Dtegra=disabled -Dcairo-tests=disabled \
		-Dvalgrind=disabled -Dman-pages=disabled -Dtests=false
	ninja -j "${JOBS:-8}" -C "drm-$abi" install
	test -f "$TOP/prefix-$abi/lib/libdrm.a"
	if compgen -G "$TOP/prefix-$abi/lib/libdrm.so*" >/dev/null; then echo "STOP: unexpected shared libdrm"; exit 1; fi
}

build_mesa() {
	local abi=$1
	echo "=== mesa $abi"
	test ! -e "mesa-$abi" && test ! -e "out-$abi"
	meson setup "mesa-$abi" "$MESA" --cross-file "cross-$abi.ini" \
		--prefix "$TOP/out-$abi" --libdir lib --buildtype release --wrap-mode=nodownload \
		-Db_ndebug=true \
		-Dplatforms=android -Dplatform-sdk-version=$SDK \
		-Dandroid-stub=false -Dandroid-libbacktrace=disabled \
		-Dandroid-libperfetto=disabled -Dandroid-strict=false \
		-Dgallium-drivers=panfrost -Dvulkan-drivers=panfrost \
		-Dgallium-rusticl=false -Dpanfrost-rust=false -Dgallium-va=disabled \
		-Degl=enabled -Dgles1=enabled -Dgles2=enabled -Dopengl=true \
		-Dglx=disabled -Dgbm=disabled -Dllvm=disabled \
		-Degl-lib-suffix=_mesa -Dgles-lib-suffix=_mesa \
		-Dmesa-clc=system -Dprecomp-compiler=system \
		-Dallow-fallback-for=[] -Dxmlconfig=disabled -Dexpat=disabled -Dzstd=disabled \
		-Dvalgrind=disabled -Dlibunwind=disabled -Dlmsensors=disabled \
		-Dbuild-tests=false -Dperfetto=false -Dvulkan-layers=[] \
		-Dtools=[] -Dvideo-codecs=[]
	grep -q "u_gralloc_imapper4_api" "mesa-$abi/build.ninja" || {
		echo "ERROR: Mesa did not enable the gralloc4 (IMapper 4.0) backend"
		exit 1
	}
	ninja -j "${JOBS:-8}" -C "mesa-$abi" install
	mkdir -p "stripped-$abi"
	test -z "$(ls -A "stripped-$abi")"
	# Every versioned LLNDK reference must name a version the vendor stub
	# defines (Soong's check_elf_file rejects the rest).
	local defined used v
	defined=$(for s in "$TOP/llndk-$abi"/*.so; do "$TC/llvm-readelf" -V "$(readlink -f "$s")"; done |
		sed -n 's/.*Name: \(LIB[A-Z_0-9]*\).*/\1/p' | sort -u)
	used=$("$TC/llvm-readelf" --dyn-syms "out-$abi"/lib/*.so |
		sed -n 's/.* UND .*@\(LIB\(LOG\|SYNC\|NATIVEWINDOW\)[A-Z_0-9]*\)$/\1/p' | sort -u)
	for v in $used; do
		grep -qx "$v" <<<"$defined" || {
			echo "ERROR: $abi references $v, which no vendor stub defines"
			exit 1
		}
	done
	for name in libEGL_mesa.so libGLESv1_CM_mesa.so libGLESv2_mesa.so libgallium_dri.so libvulkan_panfrost.so; do
		local f="out-$abi/lib/$name"
		test -f "$f"
		"$TC/llvm-strip" --strip-unneeded -o "stripped-$abi/$(basename "$f")" "$f"
	done
}

for abi in arm64 arm; do
	case $abi in
	arm64) set -- aarch64-linux-android aarch64 aarch64 lib64 aarch64 ;;
	arm) set -- armv7a-linux-androideabi arm armv7 lib arm ;;
	esac
	build_drm "$abi" "$1" "$2" "$3"
	setup_abi "$abi" "$1" "$2" "$3" "$4" "$5"
	build_mesa "$abi"
done
echo CROSS_BUILD_OK
