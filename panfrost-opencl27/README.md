# Private Rusticl 27 runtime

Common ARM64 OpenCL runtime for Exynos9820/9825 products. Installed under
`/vendor/lib64/panfrost-opencl27`; its ICD is under
`/vendor/etc/panfrost-opencl27/icd`. The legacy ToF runtime and bridge keep
using `/vendor/lib64/panfrost-rusticl` and are independent of this package.

The Mesa provider enables Panfrost, embeds OpenCL compiler headers and libclc,
and statically links libdrm 2.4.134. LLVM 21, Clang, SPIR-V translator and NDK
libc++ are private copies. These files do not replace platform libraries.

Run `panfrost_opencl27_probe` to enumerate the GPU, compile a kernel and verify
256 computed outputs. It configures the ICD loader only in its own process.
The tested G76 reports OpenCL 3.0; the platform reports OpenCL 3.1. This is a
functional smoke test, not OpenCL conformance qualification. Rusticl warns
that the existing libclc is upstream rather than the Mesa-patched variant;
broader workload validation is needed before declaring production readiness.

Clients must deliberately load this private runtime. Android app linker
namespaces may require client-specific integration; common packaging does not
make OpenCL a public Android API. No global ICD or public-library override is
installed. Both the probe and new clients must avoid mixing this runtime and
the camera runtime's same-SONAME dependencies in one linker namespace.

`runtime-lock.json` records the exact binaries and dependency graph.

## Rebuilding

Run `python3 build-candidate.py --check` to verify binaries and pinned build
inputs. Run `python3 build-candidate.py` to create an isolated candidate under
`ROM/out/`. Set `GRAPHICS_BUILD` to a completed pinned Mesa 27 graphics
workspace when moving the build cache. Existing Android Rust/LLVM dependency
paths are recorded in `toolchain/` and `recipe.json`; no dependencies are
downloaded. `JOBS` controls parallelism. No source patches are generated and
no existing vendor binaries are installed or replaced by this recipe.

Both runtime libraries and the probe must pass Android ELF/build checks and
device testing before a rebuilt candidate is installed.
