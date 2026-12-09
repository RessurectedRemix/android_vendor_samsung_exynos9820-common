# Private desktop OpenGL runtime

ARM64 Mesa 27 EGL/Gallium runtime shared by Exynos9820/9825 products. Installed
under `/vendor/lib64/panfrost-desktop`. It uses the preserved Mesa patches,
static libdrm 2.4.134 and the platform libc++ ABI. It does not replace Android
EGL/GLES or change HWUI and RenderEngine selection.

Run `panfrost_desktop_probe` for a surfaceless OpenGL 3.1 pbuffer rendering and
pixel-readback check. `PANFROST_DESKTOP_DIR` can point the probe at a staged
candidate. The separate EGL was built without the Android platform because
Mesa's Android EGL deliberately rejects the desktop OpenGL client API.

This provides offscreen desktop contexts for explicitly integrated clients.
It is not a system libGL replacement, GLX/X11 implementation, or automatic
Android-window integration. Application linker namespaces need separate
validation. Hardware validation has been performed on beyond2lte only.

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
