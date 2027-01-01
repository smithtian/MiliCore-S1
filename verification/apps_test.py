"""Test the developer archive in a fresh directory, including loopback transport and GUI."""
import hashlib
import importlib.machinery
import os
from pathlib import Path
import subprocess as sp
import sys
import tempfile
import tkinter as tk
from zipfile import ZipFile

root=Path(__file__).resolve().parents[1]
d=Path(tempfile.mkdtemp(prefix='MX test ',dir=root/'build'))
for package in ('MiliOS-2.7','MiliSDK-2.7'):
    with ZipFile(root/'build'/(package+'.zip')) as z:
        for row in z.read('SHA256SUMS.txt').decode().splitlines():
            digest,name=row.split('  ',1)
            assert hashlib.sha256(z.read(name)).hexdigest()==digest
        if 'MiliSDK' in package:
            assert not any(name.endswith(('.mci','.sv','.bit')) for name in z.namelist())
            z.extractall(d)
print('PASS manifests',d,flush=True)
os.chdir(d)
def call(*args):
    sp.run([sys.executable,'sdk/apps.py',*args],check=True)
call('setup')
sys.path.insert(0,str(d/'sdk'))
import apps
import mouse
assert mouse.packet(-50,481,True)==b"ptr 0004791\n"
assert mouse.packet(639,1)==b"ptr 6390010\n"
class Fake:
    def __init__(self):
        self.data=bytearray()
        self.lines=[b'MX HEADER\r\n',b'OK PUT hi 176\r\n']
    def write(self, chunk):
        self.data.extend(chunk)
        return len(chunk)
    def read(self,n):
        return b'+'
    def readline(self,n):
        return self.lines.pop(0)
for name in ('hello','pulse','colors','counter'):
    call('new','My '+name,'-t',name)
    call('build','My '+name)
    data=apps.read_image(Path('My '+name)/'out/app.mxe')
    assert data==(d/'prebuilt'/(name+'.mxe')).read_bytes()
    link=Fake()
    apps.request(link,'put','hi',data)
    assert link.data==b'put hi\n'+data
    try:
        apps.request(link,'put','hi',data[:-1]+bytes([data[-1]^1]))
        raise AssertionError('CRC accepted')
    except ValueError:
        pass
for cmd,name in [('save','hi'),('forget','hi'),('files',''),('start',''),('deskfiles',''),('settings',''),('about',''),('bars',''),('home','')]:
    link=Fake()
    link.lines=[('OK '+cmd.upper()+'\r\n').encode()]
    apps.request(link,cmd,name)
    assert link.data==(cmd+(' '+name if name else '')+'\n').encode()
print('PASS exact developer rebuilds, serial chunks and CRC')
gui=importlib.machinery.SourceFileLoader('launcher',str(d/'sdk/launcher.pyw')).load_module()
window=tk.Tk()
window.withdraw()
app=gui.Launcher(window)
app.events.put(('rows',[['hi','176','a33cdfd5']]))
app.poll()
assert app.tree.set(app.tree.get_children()[0],'name')=='hi'
window.destroy()
print('PASS launcher startup and list rendering')
