"""Create the Windows app development kit from tested outputs."""
from pathlib import Path
from zipfile import ZipFile, ZIP_DEFLATED
import hashlib
import subprocess as sp
from mc import ROOT, SDK, KERNEL, REV, build

dest=ROOT/'build/MiliCore-S1-SDK-2.8.1.zip'
if sp.check_output(['git','rev-parse','HEAD'],cwd=KERNEL,text=True).strip()!=REV:
    raise RuntimeError('Wrong kernel version')
sp.run(['git','diff','--exit-code','HEAD'],cwd=KERNEL,check=True)

if 'All user specified timing constraints are met.' not in (ROOT/'build/timing.rpt').read_text():
    raise RuntimeError('Check timing before packaging the FPGA image')

manifest=[]
with ZipFile(dest.with_suffix('.tmp'),'w',compression=ZIP_DEFLATED,compresslevel=5) as z:
    def add(p, name=None):
        name=name or p.relative_to(ROOT).as_posix()
        data=p.read_bytes()
        manifest.append(f'{hashlib.sha256(data).hexdigest()}  {name}')
        z.writestr(name,data)
    for wheel in ('pyserial-3.5-py2.py3-none-any.whl','ziglang-0.13.0-py3-none-win_amd64.whl'):
        add(ROOT/'build/wheels'/wheel)
    for tree in ('firmware','milios','sdk','scripts','verification','rtl','.vscode'):
        for f in sorted((ROOT/tree).rglob('*')):
            if f.is_file() and not {'out','__pycache__'}.intersection(f.parts):
                add(f)
    import lvbuild
    lvbuild.prepare()
    for path in ('lvgl.h','LICENCE.txt'):
        add(lvbuild.LV/path)
    for f in sorted((lvbuild.LV/'src').rglob('*')):
        if f.is_file() and f.suffix in ('.h','.c') and 'simsun' not in f.name:
            add(f)
    revision=ROOT/'build/LVGL-REV'
    revision.write_text(lvbuild.REV)
    add(revision,'build/lvgl/REV')
    import netbuild
    netbuild.flags()
    add(netbuild.LW/'COPYING')
    for f in sorted((netbuild.LW/'src').rglob('*')):
        if f.is_file() and f.suffix in ('.h','.c'):
            add(f)
    marker=ROOT/'build/LWIP-REV'
    marker.write_text(netbuild.REV)
    add(marker,'build/lwip/REV')
    add(ROOT/'V28.md','START-HERE.md')
    for f in sorted(ROOT.glob('*.md')):
        add(f)
    for name in ('board.bit','area.rpt','timing.rpt','route.rpt','stage2.mci','ddr_app.elf',
                 'ddr_app.mci','ddr_hello.elf','ddr_hello.mci','compact.hex'):
        add(ROOT/'build'/name)
    for path in ['LICENSE.md','tasks.c','list.c','queue.c','portable/MemMang/heap_4.c',
                 *sorted(f.relative_to(KERNEL) for f in (KERNEL/'include').glob('*.h'))]:
        add(KERNEL/path,'sdk/kernel/'+Path(path).as_posix())
    for p in sorted((SDK/'examples').iterdir()):
        if p.is_dir():
            image=build(p)
            for ext in [image.suffix[1:],'elf']:
                add(p/'out'/('app.'+ext),f'prebuilt/{p.name}.{ext}')
    z.writestr('SHA256SUMS.txt','\n'.join(manifest)+'\n')
dest.with_suffix('.tmp').replace(dest)
print(dest, dest.stat().st_size)
