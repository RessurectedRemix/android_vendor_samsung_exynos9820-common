#!/usr/bin/env python3
"""Host bindgen adapter: normalize only the pinned Rust development version.
For actual header generation, use the Android NDK compiler's include search list.
No generated Rust code or source files are edited.
"""
import json, os, pathlib, sys

def arguments(args, config):
    if '--' not in args:
        return args[:]  # --version/--help, etc.
    split=args.index('--'); options=args[:split]; clang=args[split+1:]
    for i,a in enumerate(options):
        if a=='--rust-target':
            if i+1>=len(options): raise ValueError('Missing Rust target value')
            if options[i+1]=='1.93.1-dev': options[i+1]='1.93.1'
        elif a=='--rust-target=1.93.1-dev': options[i]='--rust-target=1.93.1'
    # Meson owns the explicit header and project include flags. Refuse conflicting target flags.
    if any(a in ('-target','--target','-isysroot','--sysroot','-resource-dir') or a.startswith(('--target=','--sysroot=','-resource-dir=')) for a in clang):
        raise ValueError('Unexpected pre-existing target/sysroot flag; review build command')
    cpp=any(a.startswith('-std=c++') or a.startswith('-std=gnu++') for a in clang) or any(a=='-x' and i+1<len(clang) and clang[i+1] in ('c++','c++-header') for i,a in enumerate(clang))
    # Header search paths are discovered from the exact pinned NDK C/C++ driver.
    flags=['--target=aarch64-linux-android29','--sysroot='+config['sysroot'],'-nostdinc']
    for d in config['cpp_includes' if cpp else 'c_includes']: flags+=['-isystem',d]
    return options+['--no-include-path-detection','--']+clang+flags

def main():
    config=json.loads(pathlib.Path(__file__).with_suffix('.json').read_text()); env=dict(os.environ)
    for k in list(env):
        if k.startswith('BINDGEN_EXTRA_CLANG_ARGS'): env.pop(k)
    env['LIBCLANG_PATH']=config['libclang']; env['CLANG_PATH']=config['clang']
    args=arguments(sys.argv[1:],config)
    os.execve(config['bindgen'],[config['bindgen'],*args],env)
if __name__=='__main__': main()
