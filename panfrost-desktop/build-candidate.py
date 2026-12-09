#!/usr/bin/env python3
"""Build a private Mesa API candidate without installing it into the ROM."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--configure-only", action="store_true")
    args = parser.parse_args()
    root = Path(__file__).resolve().parent
    recipe = json.loads((root / "recipe.json").read_text())
    lock = json.loads((root / "runtime-lock.json").read_text())
    for name, data in lock["libraries"].items():
        if digest(root / "lib64" / name) != data["sha256"]:
            raise RuntimeError("Runtime checksum mismatch: " + name)
    rom = Path(os.environ.get("ROM", str(root.parents[3])))
    graphics = Path(os.environ.get("GRAPHICS_BUILD", recipe["graphics_build"]))
    mesa = graphics / "sources/mesa-main"
    if (mesa / "VERSION").read_text().strip() != "27.0.0-devel":
        raise RuntimeError("Expected pinned Mesa 27 source")
    patch_lock = root.parent / "panfrost-mesa/build/patched-source.sha256"
    for line in patch_lock.read_text().splitlines():
        expected, name = line.split(maxsplit=1)
        if digest(mesa / name.lstrip("*")) != expected:
            raise RuntimeError("Preserved patch mismatch: " + name)
    for name, data in recipe["dependencies"].items():
        path = Path(data["path"])
        try:
            path = graphics / path.relative_to(recipe["graphics_build"])
        except ValueError:
            pass
        if digest(path) != data["sha256"]:
            raise RuntimeError("Build dependency mismatch: " + name)
    if args.check:
        print("Runtime, preserved source patches and build dependencies verified")
        return
    out = rom / "out"
    out.mkdir(exist_ok=True)
    work = Path(tempfile.mkdtemp(prefix=root.name + "-build.", dir=out))
    print("Build workspace:", work, flush=True)
    shutil.copytree(mesa, work / "mesa", ignore=shutil.ignore_patterns(".git"))
    cache = Path(recipe["rust_crate_cache"])
    if recipe["kind"] == "opencl":
        shutil.copytree(cache, work / "mesa/subprojects/packagecache", dirs_exist_ok=True)
    substitutions = {"@WORK@": str(work), "@ROM@": str(rom),
                     "@GRAPHICS_BUILD@": str(graphics)}
    for template in (root / "toolchain").iterdir():
        text = template.read_text()
        for key, value in substitutions.items():
            text = text.replace(key, value)
        target = work / template.name
        target.write_text(text)
        target.chmod(template.stat().st_mode)
    env = dict(os.environ)
    env["PATH"] = str(graphics / "native-prefix/bin") + ":" + recipe["python_bin"] + ":" + env["PATH"]
    command = ["meson", "setup", str(work / "build"), str(work / "mesa"),
               "--cross-file", str(work / "android.ini"), "--buildtype=release",
               "--prefix", str(work / "install"), "--libdir=lib", "--wrap-mode=nodownload"]
    if (work / "native.ini").exists():
        command += ["--native-file", str(work / "native.ini")]
    for name, value in recipe["options"].items():
        value = json.dumps(value) if isinstance(value, (bool, list)) else str(value)
        command.append("-D" + name + "=" + value)
    with (work / "build.log").open("w") as log:
        subprocess.run(command, env=env, stdout=log, stderr=subprocess.STDOUT, check=True)
        if args.configure_only:
            print("Configuration verified:", work / "build")
            return
        targets = json.loads((work / "build/meson-info/intro-targets.json").read_text())
        selected = [t for t in targets if t["type"] == "shared library" and
                    t["name"] in recipe["targets"]]
        if len(selected) != len(recipe["targets"]):
            raise RuntimeError("Expected private runtime targets are missing")
        outputs = [Path(f) for t in selected for f in t["filename"]]
        subprocess.run(["ninja", "-j" + os.environ.get("JOBS", "16"), "-C", str(work / "build"),
                        *[str(p.relative_to(work / "build")) for p in outputs]],
                       env=env, stdout=log, stderr=subprocess.STDOUT, check=True)
    candidate = work / "candidate"
    candidate.mkdir()
    for path in outputs:
        target = candidate / path.name
        shutil.copy2(path, target)
        subprocess.run([recipe["strip"], "--strip-unneeded", str(target)], check=True)
        subprocess.run(["patchelf", "--remove-rpath", str(target)], check=True)
    for name in recipe["support_libraries"]:
        source = root.parent / "panfrost-rusticl/lib64" / name
        if digest(source) != lock["libraries"][name]["sha256"]:
            raise RuntimeError("Camera runtime dependency changed: " + name)
        shutil.copy2(source, candidate / name)
    manifest = {p.name: digest(p) for p in candidate.iterdir()}
    (work / "candidate-sha256.json").write_text(json.dumps(manifest, indent=2) + "\n")
    print("Candidate:", candidate)
    print("ROM binaries unchanged; run ELF and device probes before installation.")


if __name__ == "__main__":
    main()
