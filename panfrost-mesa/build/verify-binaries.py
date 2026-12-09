#!/usr/bin/env python3
"""Conservative pre-install ELF comparison. Does not install anything."""
import argparse, hashlib, json, pathlib, re, subprocess, sys
p=argparse.ArgumentParser()
p.add_argument('--top',type=pathlib.Path,required=True)
p.add_argument('--readelf',required=True)
p.add_argument('--rom',type=pathlib.Path,required=True)
p.add_argument('--product',required=True)
a=p.parse_args()
names=('libEGL_mesa.so','libGLESv1_CM_mesa.so','libGLESv2_mesa.so','libgallium_dri.so','libvulkan_panfrost.so')

def require(ok,msg):
    if not ok: raise RuntimeError(msg)
def run(*args): return subprocess.check_output([a.readelf,*map(str,args)],text=True)
def digest(path): return hashlib.sha256(path.read_bytes()).hexdigest()
def readelf(path):
    hdr=run('-h',path); dyn=run('-d',path); symbols=run('--wide','--dyn-syms',path)
    exports=set(); imports=set(); all_exports=set()
    for line in symbols.splitlines():
        f=line.split()
        if len(f)<8 or not re.fullmatch(r'\d+:',f[0]): continue
        name=f[7]; binding=f[4]; vis=f[5]; ndx=f[6]
        if binding not in ('GLOBAL','WEAK','UNIQUE'): continue
        if ndx=='UND':
            if binding!='WEAK': imports.add(name.replace('@@','@'))
        elif vis in ('DEFAULT','PROTECTED'):
            all_exports.add(name.replace('@@','@'))
            if '@@' in name: all_exports.add(name.split('@')[0])
            exports.add(name.split('@')[0])
    return {'class':re.search(r'Class:\s*(\S+)',hdr)[1], 'machine':re.search(r'Machine:\s*(.*)',hdr)[1].strip(),
            'type':re.search(r'Type:\s*(\S+)',hdr)[1], 'soname':re.findall(r'\(SONAME\).*?\[(.*?)\]',dyn),
            'needed':set(re.findall(r'\(NEEDED\).*?\[(.*?)\]',dyn)), 'paths':re.findall(r'\((?:RPATH|RUNPATH)\).*?\[(.*?)\]',dyn),
            'exports':exports, 'all_exports':all_exports, 'imports':imports}
report=[]
for abi,lib,cls,mach in [('arm','lib','ELF32','ARM'),('arm64','lib64','ELF64','AArch64')]:
    newdir=a.top/f'stripped-{abi}'; olddir=a.top/'baseline'/lib
    require({x.name for x in newdir.iterdir()}==set(names),f'{abi}: unexpected output names')
    new={name:readelf(newdir/name) for name in names}
    old={name:readelf(olddir/name) for name in names}
    out=a.rom/'out/target/product'/a.product
    for name in names:
        n,o=new[name],old[name]
        require(n['class']==cls and n['machine']==mach and n['type']=='DYN',f'{abi}/{name}: wrong ELF architecture/type')
        require(n['soname']==o['soname']==[name],f'{abi}/{name}: SONAME changed')
        require(not n['paths'],f'{abi}/{name}: unexpected runtime search path')
        require(not any(x.startswith('libdrm.so') for x in n['needed']),f'{abi}/{name}: dynamic libdrm dependency')
        require(n['needed']<=o['needed'],f'{abi}/{name}: new DT_NEEDED entries: {sorted(n["needed"]-o["needed"])}')
        # The whole Mesa library set is replaced together. Internal DRI symbols
        # may evolve. Public EGL/GLES/Vulkan loader entrypoints must remain.
        if name!='libgallium_dri.so':
            public={s for s in o['exports'] if s.startswith(('egl','gl','vk'))}
            require(public<=n['exports'],f'{abi}/{name}: public exports removed: {sorted(public-n["exports"])}')
        # Check strong undefined references against direct dependencies, using
        # ROM vendor/LLNDK exports and the new Mesa group; versioned references
        # must have the matching version. No use of old Mesa providers here.
        provided=set()
        for dep in sorted(n['needed']):
            if dep in new: info=new[dep]
            else:
                candidates=[a.top/f'llndk-{abi}'/dep,out/'vendor'/lib/dep,out/'system'/lib/dep,out/'apex/com.android.runtime'/lib/'bionic'/dep]
                found=next((x for x in candidates if x.is_file()),None)
                require(found is not None,f'{abi}/{name}: cannot locate runtime provider {dep}')
                info=readelf(found)
                require(info['class']==cls and info['machine']==mach,f'{abi}/{name}: wrong ABI of provider {dep}')
            provided |= info['all_exports']
        missing=n['imports']-provided
        require(not missing,f'{abi}/{name}: unresolved direct strong imports: {sorted(missing)}')
        report.append({'abi':abi,'file':name,'sha256':digest(newdir/name),'baseline_sha256':digest(olddir/name),'needed':sorted(n['needed']),'public_exports':len(n['exports']),'strong_imports':len(n['imports'])})
        print(f'ELF_VERIFIED: {abi}/{name}')
(a.top/'elf-verification.json').write_text(json.dumps(report,indent=2)+'\n')
print('ELF_VERIFIED: 10/10 (static checks only)')
