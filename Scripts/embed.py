"""Relocate the installed Homebrew media tool and transitive libraries for local use."""
from pathlib import Path
import shutil, subprocess as sp, sys, os
app=Path(sys.argv[1])/'Contents'
libs=app/'Frameworks'
libs.mkdir(exist_ok=True)
seen={}
def run(*a): return sp.check_output(a,text=True).strip()
def embed(source,target):
    source=source.resolve()
    if target.name in seen:
        assert seen[target.name]==source
        return
    seen[target.name]=source
    shutil.copy2(source,target)
    os.chmod(target,0o755)
    args=[]
    if target.suffix=='.dylib':
        args+=['-id','@loader_path/'+target.name]
    deps=run('otool','-L',source).splitlines()[1:]
    for line in deps:
        old=line.strip().split(' (compatibility')[0]
        if old.startswith(('/usr/lib/','/System/Library/')):continue
        dep=Path(old.replace('@loader_path',str(source.parent)))
        if dep.resolve()==source:continue
        if not dep.is_absolute():raise ValueError((source,old))
        embed(dep,libs/dep.name)
        args+=['-change',old,'@executable_path/../Frameworks/'+dep.name]
    if args:sp.check_call(['install_name_tool',*args,target],stderr=sp.DEVNULL)
    sp.check_call(['codesign','-fs','-',target],stderr=sp.DEVNULL)
embed(Path(shutil.which('ffmpeg')),app/'MacOS'/'ffmpeg')
print('Embedded',len(seen),'media components')
licenses=app/'Resources'/'Media'
licenses.mkdir(exist_ok=True)
for f in Path(shutil.which('ffmpeg')).resolve().parents[1].glob('COPYING*'):
    shutil.copy2(f,licenses)
(licenses/'components.txt').write_text('\n'.join(str(path) for path in seen.values()))

