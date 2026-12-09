# Mesa Panfrost prebuilts

Mesa 27.0.0-devel and static libdrm 2.4.134 for Exynos9820/9825.
The ARM and ARM64 EGL/GLES, Gallium and PanVK binaries match the verified
Mesa 27 build candidate. `provenance.json` pins versions and source archive
checksums; `binaries.sha256` records every installed prebuilt.

The retained patches provide Android FP16/10-bit EGL formats and safe
streaming tiled-to-linear conversion with CRC/backing ownership preserved.
The build uses Android API 34, IMapper 4.0, NDK r29 and platform libc++ headers
with vendor/LLNDK linkage. libdrm is linked statically. The Linaro allocator,
codec and composer integration remains in its existing repositories.

## Rebuilding

The recipe uses the exact source archives supplied for the Mesa 27 update,
not the older ROM `external/mesa3d`. Set `SOURCE_DIR` to a directory containing
`mesa.zip` and `libdrm.zip` matching `build/SOURCE_SHA256SUMS`. Its default is
the existing server archive cache. The archives are inputs, not downloaded
or committed again. `HOST_TOOLS`, `NDK`, `LIBCXX`, `ROM`, `PRODUCT`, `JOBS`,
`NATIVE_LLVM_CONFIG` and `NATIVE_PKG_CONFIG_PATH` can select existing tools.

```sh
bash build-mesa.sh --check
PRODUCT=beyond2lte JOBS=8 bash build-mesa.sh
```

Each build creates a new workspace under the selected ROM's `out/`, retains
the live binary baseline, checks source and patch hashes, runs the preserved
linearization tests, builds matching host generators and both Android ABIs,
and verifies ELF architecture, SONAMEs, entrypoints and runtime imports.
Success produces a `candidate/` directory. It does not install, commit or
replace vendor binaries. Device rendering tests are separate from ELF checks.
The legacy `prepare_mesa.py` is retained for historical reference; this recipe
uses the pinned Mesa 27 patches instead.

## API scope

GLES is the active Android renderer. Experimental Bifrost PanVK enumeration
is enabled by `vendor.mesa.pan.i.want.a.broken.vulkan.driver=1` in the common
tree. The current installed PanVK reports Vulkan 1.3.370; rendering remains
subject to device validation. HWUI and RenderEngine continue to use Skia GL.

The general OpenCL runtime is built and packaged separately from this
graphics build. The existing private camera Rusticl runtime and ToF bridge
retain their current installation paths and dependencies.
