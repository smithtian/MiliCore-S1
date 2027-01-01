"""Export separate developer and board-owner archives."""
from pathlib import Path
from zipfile import ZipFile, ZIP_DEFLATED, ZIP_STORED
import hashlib
import apps
import mc

root=apps.SDK.parent
out=root/'build'


def export(name, files):
    dest=out/(name+'.zip')
    entries=[]
    with ZipFile(dest.with_suffix('.tmp'),'w',compression=ZIP_DEFLATED) as z:
        for archive,original in files.items():
            data=(root/original).read_bytes()
            entries.append(f'{hashlib.sha256(data).hexdigest()}  {archive}')
            z.writestr(archive,data,compress_type=ZIP_STORED if archive.endswith('.whl') else ZIP_DEFLATED)
        z.writestr('SHA256SUMS.txt','\n'.join(entries)+'\n')
    dest.with_suffix('.tmp').replace(dest)
    print(dest,dest.stat().st_size)


if __name__=='__main__':
    files={f'sdk/{name}':f'sdk/{name}' for name in
           ('module.h','display.h','gui.h','mouse.py','screen.py','module.c','module.ld','apps.py','launcher.pyw')}
    files['README.md']='MX01.md'
    files['V27.md']='V27.md'
    for wheel in ('pyserial-3.5-py2.py3-none-any.whl','ziglang-0.13.0-py3-none-win_amd64.whl'):
        files['build/wheels/'+wheel]='build/wheels/'+wheel
    for name in ('hello','pulse','colors','counter'):
        project=apps.SDK/'examples'/name
        files[f'prebuilt/{name}.mxe']=apps.build(project)
        for file in ('milicore.json','src/main.c'):
            files[f'sdk/examples/{name}/{file}']=project/file
    export('MiliSDK-2.7',files)
    shell=mc.build(apps.SDK/'examples/shell')
    desktop=mc.build(apps.SDK/'examples/desktop')
    export('MiliOS-2.7',{'desktop.mci':desktop,'shell.mci':shell,'README.md':'V27.md','V26.md':'V26.md','V2.md':'V2.md','OFL.txt':'milios/OFL.txt','LVGL.txt':'build/lvgl/LICENCE.txt','MX01-host.md':'MX01-host.md',
        'scripts/upload.py':'scripts/upload.py','scripts/images.py':'scripts/images.py',
        'build/wheels/pyserial-3.5-py2.py3-none-any.whl':'build/wheels/pyserial-3.5-py2.py3-none-any.whl'})
