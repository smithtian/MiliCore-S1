import sys
import subprocess as sp
from pathlib import Path
root=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(root/'sdk'))
import lvbuild
from mc import ZIG
from PIL import Image
out=root/'build'
flags=lvbuild.prepare()+['-I'+str(root/'sdk'),'-O1']
objects=lvbuild.objects(ZIG,flags)
exe=out/'ui_test.exe'
sp.run([ZIG,'cc',*flags,'-I'+str(root/'firmware'),root/'verification/desktop.c',*objects,'-o',exe],check=True)
sp.run([exe],check=True,cwd=out)
Image.frombytes('RGB',(640,480),(out/'desktop.raw').read_bytes(),'raw','BGR;16').save(out/'desktop27.png')
Image.frombytes('RGB',(640,480),(out/'counter.raw').read_bytes(),'raw','BGR;16').save(out/'counter27.png')
