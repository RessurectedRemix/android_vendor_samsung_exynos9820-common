#!/usr/bin/env python3
"""Narrow shared-only LLVM config adapter derived from the retained Android build metadata."""
import json, pathlib, sys, re
cfg=json.loads(pathlib.Path(__file__).with_name('target-llvm-config.json').read_text())
p=pathlib.Path(cfg['prefix']); args=sys.argv[1:]
components=set(cfg['components']); requested={a.lower() for a in args if not a.startswith('-')}
if not requested <= components or '--link-static' in args:
    sys.exit('Unsupported LLVM target components/static link: '+str(args))
values={'--version':cfg['version'],'--prefix':str(p),'--bindir':str(p/'bin'),
 '--includedir':str(p/'include'),'--libdir':str(p/'lib'),'--cmakedir':str(p/'lib/cmake/llvm'),
 '--cppflags':'-I'+str(p/'include')+' '+cfg['cppflags'], '--cflags':'-I'+str(p/'include')+' '+cfg['cflags'],
 '--cxxflags':'-I'+str(p/'include')+' '+cfg['cxxflags'], '--ldflags':'-L'+str(p/'lib'),
 '--components':' '.join(sorted(components)), '--has-rtti':cfg['rtti'], '--shared-mode':'shared',
 '--libs':'-lLLVM','--libnames':'libLLVM.so','--libfiles':str(p/'lib/libLLVM.so'), '--system-libs':'',
 '--targets-built':cfg['targets'],'--host-target':cfg['triple'], '--build-mode':'Release', '--assertion-mode':cfg['assertions']}
for a in args:
    if a=='--link-shared' or not a.startswith('-'): continue
    if a not in values: sys.exit('Unsupported target llvm-config option: '+a)
    print(values[a])
